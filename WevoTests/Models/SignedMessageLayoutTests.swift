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
    nonisolated private static let p256Key = #"{"crv":"P-256","kty":"EC","x":"x","y":"y"}"#
    nonisolated private static let otherP256Key = #"{"crv":"P-256","kty":"EC","x":"x2","y":"y2"}"#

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
    ]
    /// A valid v2 record cannot be verified before #154, so for now it is refused in the same way.
    nonisolated private static let notV1 = mislabelled + [Case(version: 2, keys: [mldsaKeys[0], mldsaKeys[1]])]

    private func layout(_ version: Int, _ keys: [String]) -> SignedMessageLayout? {
        try? SignedMessageLayout(signatureVersion: version, participantPublicKeys: keys)
    }

    @Test func testChoosesLayoutFromVersion() {
        #expect(layout(1, [Self.p256Key, Self.otherP256Key]) == .v1)
        #expect(layout(2, [Self.mldsaKeys[0], Self.mldsaKeys[1]]) == .v2)
    }

    @Test(arguments: mislabelled)
    func testRejectsVersionThatDoesNotFitKeys(testCase: Case) {
        #expect(layout(testCase.version, testCase.keys) == nil)
    }

    @Test(arguments: SignedMessageV2Vectors.shared.rejectedProposes.filter { $0.replace.signatureVersion != nil })
    func testRejectsVectorsWithWrongVersion(vector: SignedMessageV2Vectors.RejectedPropose) {
        let propose = vector.applied(to: Self.vectors.proposes[0])
        #expect(layout(propose.signatureVersion, [propose.creatorPublicKey] + propose.counterpartyPublicKeys) == nil)
    }

    @Test(arguments: [SignedMessageLayout.Unsupported.unknownVersion, .versionDoesNotFitKeys, .notAvailable])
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

    @Test(arguments: notV1)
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

    @Test(arguments: notV1)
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
                .execute(proposeID: local.id, serverPropose: server)
        }
        let result = try await CheckProposeServerStatusUseCaseImpl(keychainRepository: keychain, apiClient: client)
            .execute(propose: local, serverURLs: ["https://example.com"], myPublicKey: local.creatorPublicKey)

        #expect(proposes.updatedPropose == nil)
        #expect(result.pendingServerUpdate == nil)
        #expect(keychain.verifySignatureCalledWithMessages.isEmpty)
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
                .execute(proposeID: local.id, serverPropose: server)
        }
        let result = try await CheckProposeServerStatusUseCaseImpl(keychainRepository: keychain, apiClient: client)
            .execute(propose: local, serverURLs: ["https://example.com"], myPublicKey: local.creatorPublicKey)

        #expect(proposes.updatedPropose == nil)
        #expect(result.pendingServerUpdate == nil)
        #expect(keychain.verifySignatureCalledWithMessages.isEmpty)
    }

    @Test(arguments: notV1)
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

    @Test func testCreateRejectsMLDSACounterparty() async {
        let keychain = MockKeychainRepository()
        keychain.getIdentityResult = Identity(id: UUID(), nickname: "Me", publicKey: Self.p256Key)
        let spaces = MockSpaceRepository()
        spaces.fetchByIDResult = Space(
            id: UUID(), name: "Space", url: "", defaultIdentityID: nil, orderIndex: 0, createdAt: .now, updatedAt: .now
        )
        let useCase = CreateProposeUseCaseImpl(
            keychainRepository: keychain, spaceRepository: spaces, proposeRepository: MockProposeRepository()
        )

        await #expect(throws: SignedMessageLayout.Unsupported.versionDoesNotFitKeys) {
            try await useCase.execute(identityID: UUID(), spaceID: UUID(), message: "hi", counterpartyPublicKey: Self.mldsaKeys[0])
        }
        #expect(keychain.signMessageCalledWithMessage == nil)
    }
}
