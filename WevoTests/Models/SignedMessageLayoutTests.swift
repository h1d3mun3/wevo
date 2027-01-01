//
//  SignedMessageLayoutTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// The layout follows `signatureVersion`, and nothing is signed or verified as v1 unless the record
/// says v1 and its keys fit.
struct SignedMessageLayoutTests {
    nonisolated private static let vectors = SignedMessageV2Vectors.shared
    nonisolated private static let mldsaKeys = vectors.keys.map(\.publicKey)
    nonisolated private static let p256Key = P256KeyVector.jwk
    nonisolated private static let otherP256Key = P256KeyVector.otherJWK

    nonisolated struct Case {
        let version: Int
        let keys: [String]
    }

    nonisolated private static let mislabelled = [
        Case(version: 2, keys: [p256Key, otherP256Key]),
        Case(version: 1, keys: [mldsaKeys[0], mldsaKeys[1]]),
        Case(version: 1, keys: [p256Key, mldsaKeys[1]]),
        Case(version: 2, keys: [mldsaKeys[0], p256Key]),
        Case(version: 3, keys: [mldsaKeys[0], mldsaKeys[1]]),
        Case(version: 0, keys: [p256Key, otherP256Key]),
    ] + keysNotForV1.flatMap { key in
        [Case(version: 1, keys: [key, p256Key]), Case(version: 1, keys: [p256Key, key])]
    }
    /// One such key is enough to refuse a v1 propose, whoever holds it.
    nonisolated private static let keysNotForV1 = P256KeyVector.unverifiable + [
        mldsaKeys[0],
        // Calls itself ML-DSA, but has P-256 coordinates.
        P256KeyVector.jwk.replacingOccurrences(of: #""EC""#, with: #""AKP""#),
    ]
    /// Nothing is signed in v2 yet, either.
    nonisolated private static let notV1 = mislabelled + [Case(version: 2, keys: [mldsaKeys[0], mldsaKeys[1]])]

    private func layout(_ version: Int, _ keys: [String]) -> SignedMessageLayout? {
        try? SignedMessageLayout(signatureVersion: version, participantPublicKeys: keys)
    }

    @Test func testChoosesLayoutFromVersion() {
        #expect(layout(1, [Self.p256Key, Self.otherP256Key]) == .v1)
        #expect(layout(2, [Self.mldsaKeys[0], Self.mldsaKeys[1]]) == .v2)
    }

    /// Every spelling that releases verify with goes on being accepted, for either participant.
    @Test(arguments: [P256KeyVector.jwk] + P256KeyVector.otherVerifiableSpellings)
    func testV1AcceptsEverySpellingOfAP256Key(key: String) async throws {
        #expect(layout(1, [key, Self.otherP256Key]) == .v1)
        #expect(layout(1, [Self.otherP256Key, key]) == .v1)

        // With real signatures, as another device made them.
        let privateKey = PrivateKeyMaterial(suiteID: .p256V1, bytes: P256KeyVector.privateKey)
        let id = UUID(), createdAt = Date(timeIntervalSince1970: 1_798_535_287.006)
        let proposed = SignedMessage.proposed(
            proposeID: id, contentHash: "message".sha256HashedString, creatorPublicKey: key,
            counterpartyPublicKeys: [Self.otherP256Key], createdAt: createdAt
        )
        let timestamp = "2026-12-30T00:00:00.000Z"
        let dissolved = SignedMessage.operation(
            .dissolved, proposeID: id, contentHash: "message".sha256HashedString, signerPublicKey: key, timestamp: timestamp
        )
        let propose = Propose(
            id: id, spaceID: UUID(), message: "message", creatorPublicKey: key,
            creatorSignature: try privateKey.signature(for: proposed).base64EncodedString(),
            counterpartyPublicKey: Self.otherP256Key,
            creatorDissolveSignature: try privateKey.signature(for: dissolved).base64EncodedString(),
            creatorDissolveTimestamp: timestamp, createdAt: createdAt, updatedAt: createdAt
        )
        let keychain = KeychainRepositoryImpl()
        let proposes = MockProposeRepository()
        try ImportProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: keychain)
            .execute(propose: propose, spaceID: UUID())
        #expect(proposes.createdPropose?.creatorPublicKey == key)
        let status = propose.verifiedLocalStatus {
            (try? keychain.verifySignature($0, for: $1, withPublicKeyString: $2)) == true
        }
        #expect(status == .dissolved)
    }

    @Test(arguments: mislabelled)
    func testRejectsVersionThatDoesNotFitKeys(testCase: Case) {
        #expect(layout(testCase.version, testCase.keys) == nil)
    }

    @Test func testSaysWhyKeysDoNotFit() {
        for version in [1, 2] {
            for keys in [[Self.p256Key, Self.mldsaKeys[1]], [Self.mldsaKeys[0], Self.p256Key]] {
                #expect(throws: SignedMessageLayout.Unsupported.mixedSuites) {
                    try SignedMessageLayout(signatureVersion: version, participantPublicKeys: keys)
                }
            }
        }
        #expect(throws: SignedMessageLayout.Unsupported.creatorIsCounterparty) {
            try SignedMessageLayout(signatureVersion: 2, participantPublicKeys: [Self.mldsaKeys[0], Self.mldsaKeys[0]])
        }
        // v1 has always allowed it.
        #expect(layout(1, [Self.p256Key, Self.p256Key]) == .v1)
    }

    @Test(arguments: SignedMessageV2Vectors.shared.rejectedProposes.filter { $0.replace.signatureVersion != nil })
    func testRejectsVectorsWithWrongVersion(vector: SignedMessageV2Vectors.RejectedPropose) {
        let propose = vector.applied(to: Self.vectors.proposes[0])
        #expect(layout(propose.signatureVersion, [propose.creatorPublicKey] + propose.counterpartyPublicKeys) == nil)
    }

    @Test(arguments: [
        SignedMessageLayout.Unsupported.unknownVersion, .versionDoesNotFitKeys, .mixedSuites, .creatorIsCounterparty, .notAvailable,
    ])
    func testEveryFailureHasAMessage(error: SignedMessageLayout.Unsupported) {
        #expect(error.errorDescription?.isEmpty == false)
    }

    // MARK: - Use cases

    private func propose(_ testCase: Case, counterpartySigned: Bool = false) -> Propose {
        Propose(
            id: UUID(), spaceID: UUID(), message: "message",
            creatorPublicKey: testCase.keys[0], creatorSignature: "creatorSig",
            counterpartyPublicKey: testCase.keys[1],
            counterpartySignSignature: counterpartySigned ? "sig" : nil,
            counterpartySignTimestamp: counterpartySigned ? "2026-12-30T00:00:00.000Z" : nil,
            signatureVersion: testCase.version, createdAt: .now, updatedAt: .now
        )
    }

    private func serverPropose(for propose: Propose, signatureVersion: Int) -> HashedPropose {
        HashedPropose(
            id: propose.id, contentHash: propose.payloadHash,
            creatorPublicKey: propose.creatorPublicKey, creatorSignature: propose.creatorSignature,
            counterparties: [ProposeCounterparty(
                publicKey: propose.counterpartyPublicKey,
                signSignature: "sig", signTimestamp: "2026-12-30T00:00:00.000Z"
            )],
            // A final status alone is enough to prompt for an update.
            status: .dissolved, signatureVersion: signatureVersion, createdAt: propose.createdAt, updatedAt: propose.updatedAt
        )
    }

    @Test(arguments: mislabelled)
    func testImportRejectsWithoutVerifying(testCase: Case) {
        let keychain = MockKeychainRepository()
        let proposes = MockProposeRepository()
        let useCase = ImportProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: keychain)

        #expect(throws: SignedMessageLayout.Unsupported.self) {
            try useCase.execute(propose: propose(testCase), spaceID: UUID())
        }
        #expect(keychain.verifySignatureCalledWithMessages.isEmpty)
        #expect(proposes.createdPropose == nil)
    }

    @Test(arguments: mislabelled)
    func testMergeAndStatusCheckTrustNoServerSignature(testCase: Case) async throws {
        let keychain = MockKeychainRepository()
        let proposes = MockProposeRepository()
        let client = MockProposeAPIClient()
        let local = propose(testCase)
        let server = serverPropose(for: local, signatureVersion: local.signatureVersion)
        proposes.fetchByIDResult = local
        client.getProposeResult = server

        #expect(throws: SignedMessageLayout.Unsupported.self) {
            try MergeServerSignaturesIntoLocalProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: keychain)
                .execute(propose: local, serverPropose: server)
        }
        let result = try await CheckProposeServerStatusUseCaseImpl(keychainRepository: keychain, apiClient: client)
            .execute(propose: local, serverURLs: ["https://example.com"], myPublicKey: local.creatorPublicKey)

        #expect(proposes.updatedPropose == nil)
        #expect(result.pendingServerUpdate == nil)
        #expect(keychain.verifySignatureCalledWithMessages.isEmpty)
    }

    /// The local record is fine, but the server names a key that v1 cannot be used with.
    @Test(arguments: keysNotForV1)
    func testMergeAndStatusCheckRejectServerRecordWithSuchAKey(key: String) async throws {
        let local = propose(Case(version: 1, keys: [Self.p256Key, Self.otherP256Key]))
        for keys in [[key, Self.otherP256Key], [Self.p256Key, key]] {
            let keychain = MockKeychainRepository()
            let proposes = MockProposeRepository()
            let client = MockProposeAPIClient()
            let server = serverPropose(for: propose(Case(version: 1, keys: keys)), signatureVersion: 1)
            proposes.fetchByIDResult = local
            client.getProposeResult = server

            #expect(throws: MergeServerSignaturesIntoLocalProposeUseCaseError.conflictingProposeIdentity) {
                try MergeServerSignaturesIntoLocalProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: keychain)
                    .execute(propose: local, serverPropose: server)
            }
            let result = try await CheckProposeServerStatusUseCaseImpl(keychainRepository: keychain, apiClient: client)
                .execute(propose: local, serverURLs: ["https://example.com"], myPublicKey: local.creatorPublicKey)

            #expect(proposes.updatedPropose == nil)
            #expect(result.pendingServerUpdate == nil)
        }
    }

    /// The signatures themselves would verify, but the record does not say what they are.
    @Test func testMergeAndStatusCheckRejectV1RecordThatServerCallsV2() async throws {
        let keychain = MockKeychainRepository()
        let proposes = MockProposeRepository()
        let client = MockProposeAPIClient()
        let local = propose(Case(version: 1, keys: [Self.p256Key, Self.otherP256Key]))
        let server = serverPropose(for: local, signatureVersion: 2)
        proposes.fetchByIDResult = local
        client.getProposeResult = server

        #expect(throws: MergeServerSignaturesIntoLocalProposeUseCaseError.conflictingProposeIdentity) {
            try MergeServerSignaturesIntoLocalProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: keychain)
                .execute(propose: local, serverPropose: server)
        }
        let result = try await CheckProposeServerStatusUseCaseImpl(keychainRepository: keychain, apiClient: client)
            .execute(propose: local, serverURLs: ["https://example.com"], myPublicKey: local.creatorPublicKey)

        #expect(proposes.updatedPropose == nil)
        #expect(result.pendingServerUpdate == nil)
        #expect(keychain.verifySignatureCalledWithMessages.isEmpty)
    }

    @Test(arguments: mislabelled)
    func testVerifiedStatusConfirmsNothing(testCase: Case) {
        #expect(propose(testCase, counterpartySigned: true).verifiedLocalStatus { _, _, _ in true } == .proposed)
    }

    @Test(arguments: notV1)
    func testNothingIsSigned(testCase: Case) async {
        let keychain = MockKeychainRepository()
        keychain.getIdentityResult = Identity(id: UUID(), nickname: "Me", publicKey: testCase.keys[1])
        let proposes = MockProposeRepository()
        let unsigned = propose(testCase)
        let signed = propose(testCase, counterpartySigned: true)

        await #expect(throws: SignedMessageLayout.Unsupported.self) {
            try await SignProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
                .execute(propose: unsigned, identityID: UUID(), serverURLs: [])
        }
        await #expect(throws: SignedMessageLayout.Unsupported.self) {
            try await DissolveProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
                .execute(propose: unsigned, identityID: UUID(), serverURLs: [])
        }
        await #expect(throws: SignedMessageLayout.Unsupported.self) {
            try await HonorProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
                .execute(propose: signed, identityID: UUID(), serverURLs: [])
        }
        await #expect(throws: SignedMessageLayout.Unsupported.self) {
            try await PartProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
                .execute(propose: signed, identityID: UUID(), serverURLs: [])
        }
        #expect(keychain.signMessageCalledWithMessage == nil)
        #expect(proposes.updatedPropose == nil)
    }

    @Test(arguments: keysNotForV1.flatMap { [[p256Key, $0], [$0, p256Key]] })
    func testCreateRejectsKeysNotForV1(keys: [String]) async {
        let keychain = MockKeychainRepository()
        keychain.getIdentityResult = Identity(id: UUID(), nickname: "Me", publicKey: keys[0])
        let spaces = MockSpaceRepository()
        let proposes = MockProposeRepository()
        spaces.fetchByIDResult = Space(
            id: UUID(), name: "Space", url: "", defaultIdentityID: nil, orderIndex: 0, createdAt: .now, updatedAt: .now
        )
        let useCase = CreateProposeUseCaseImpl(
            keychainRepository: keychain, spaceRepository: spaces, proposeRepository: proposes
        )

        let isMixed = keys.contains(Self.mldsaKeys[0])
        await #expect(throws: isMixed ? SignedMessageLayout.Unsupported.mixedSuites : .versionDoesNotFitKeys) {
            try await useCase.execute(identityID: UUID(), spaceID: UUID(), message: "hi", counterpartyPublicKey: keys[1])
        }
        #expect(proposes.createdPropose == nil)
        #expect(keychain.signMessageCalledWithMessage == nil)
    }
}
