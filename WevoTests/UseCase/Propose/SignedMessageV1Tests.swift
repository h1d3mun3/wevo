//
//  SignedMessageV1Tests.swift
//  WevoTests
//

import Testing
import Foundation
@testable import Wevo

/// Pins the exact bytes of every v1 signed message, as each signing and verifying path hands them
/// to the Keychain. v1 is frozen: stored signatures and wevo-space depend on these bytes, so a
/// failure here means the code is wrong, not the expectation.
///
/// Messages are compared as UTF-8 bytes because `String ==` treats canonically equivalent but
/// differently encoded strings as equal.
struct SignedMessageV1Tests {

    private let proposeID = UUID(uuidString: "6f9619ff-8b86-4d01-b42d-00c04fc964ff")!
    private let idString = "6F9619FF-8B86-4D01-B42D-00C04FC964FF"
    private let message = "hello"
    /// SHA-256 of "hello"
    private let contentHash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
    private let creatorKey = P256KeyVector.jwk
    private let counterpartyKey = P256KeyVector.otherJWK
    private let createdAt = Date(timeIntervalSince1970: 1789624800.123)
    private let createdAtString = "2026-09-17T06:00:00.123Z"

    // Timestamps deliberately differ in shape: they are embedded verbatim, never re-rendered.
    private let signTS = "2026-09-18T00:00:00.000Z"
    private let cpHonorTS = "2026-09-19T00:00:00Z"
    private let cpPartTS = "2026-09-20T00:00:00+09:00"
    private let crHonorTS = "2026-09-21T00:00:00.5Z"
    private let crPartTS = "2026-09-22T00:00:00.000Z"
    private let crDissolveTS = "2026-09-23T00:00:00.000Z"
    private let cpDissolveTS = "2026-09-24T00:00:00.000Z"

    // MARK: - Expected strings

    private var proposed: String {
        "proposed." + idString + contentHash + creatorKey + counterpartyKey + createdAtString
    }

    private func expected(_ verb: String, _ key: String, _ timestamp: String) -> String {
        verb + "." + idString + contentHash + key + timestamp
    }

    private func bytes(_ messages: [String]) -> [Data] {
        messages.map { Data($0.utf8) }
    }

    // MARK: - Fixtures

    private func unsignedPropose() -> Propose {
        Propose(
            id: proposeID, spaceID: UUID(), message: message,
            creatorPublicKey: creatorKey, creatorSignature: "creatorSig",
            counterpartyPublicKey: counterpartyKey,
            createdAt: createdAt, updatedAt: createdAt
        )
    }

    private func fullySignedPropose() -> Propose {
        Propose(
            id: proposeID, spaceID: UUID(), message: message,
            creatorPublicKey: creatorKey, creatorSignature: "creatorSig",
            counterpartyPublicKey: counterpartyKey,
            counterpartySignSignature: "cpSign", counterpartySignTimestamp: signTS,
            counterpartyHonorSignature: "cpHonor", counterpartyHonorTimestamp: cpHonorTS,
            counterpartyPartSignature: "cpPart", counterpartyPartTimestamp: cpPartTS,
            creatorHonorSignature: "crHonor", creatorHonorTimestamp: crHonorTS,
            creatorPartSignature: "crPart", creatorPartTimestamp: crPartTS,
            creatorDissolveSignature: "crDissolve", creatorDissolveTimestamp: crDissolveTS,
            counterpartyDissolveSignature: "cpDissolve", counterpartyDissolveTimestamp: cpDissolveTS,
            createdAt: createdAt, updatedAt: createdAt
        )
    }

    private func fullServerPropose() -> HashedPropose {
        HashedPropose(
            id: proposeID,
            contentHash: contentHash,
            creatorPublicKey: creatorKey,
            creatorSignature: "creatorSig",
            counterparties: [ProposeCounterparty(
                publicKey: counterpartyKey,
                signSignature: "cpSign", signTimestamp: signTS,
                honorSignature: "cpHonor", honorTimestamp: cpHonorTS,
                partSignature: "cpPart", partTimestamp: cpPartTS,
                dissolveSignature: "cpDissolve", dissolveTimestamp: cpDissolveTS
            )],
            honorCreatorSignature: "crHonor", honorCreatorTimestamp: crHonorTS,
            partCreatorSignature: "crPart", partCreatorTimestamp: crPartTS,
            creatorDissolveSignature: "crDissolve", creatorDissolveTimestamp: crDissolveTS,
            createdAt: createdAt,
            updatedAt: createdAt
        )
    }

    private func keychain(signingAs publicKey: String) -> MockKeychainRepository {
        let keychain = MockKeychainRepository()
        keychain.identity = Identity(id: UUID(), nickname: "Signer", publicKey: publicKey)
        keychain.signMessageResult = "signature"
        return keychain
    }

    // MARK: - Signing

    @Test func testCreateSignsProposedMessage() async throws {
        let keychain = keychain(signingAs: creatorKey)
        let spaces = MockSpaceRepository()
        let proposes = MockProposeRepository()
        // No server URL, so nothing is sent.
        spaces.fetchByIDResult = Space(id: UUID(), name: "Space", url: "", defaultIdentityID: nil, orderIndex: 0, createdAt: .now, updatedAt: .now)
        let useCase = CreateProposeUseCaseImpl(keychainRepository: keychain, spaceRepository: spaces, proposeRepository: proposes)

        try await useCase.execute(identity: keychain.identity, spaceID: UUID(), message: "  hello\n", counterpartyPublicKey: counterpartyKey)

        // The ID and creation date are generated by the use case, so read them back.
        let created = try #require(proposes.createdPropose)
        let signed = try #require(keychain.signMessageCalledWithMessage)
        let expected = "proposed." + created.id.uuidString + contentHash + creatorKey + counterpartyKey
            + ProposeAPIClient.iso8601String(from: created.createdAt)
        #expect(Data(signed.utf8) == Data(expected.utf8))
    }

    @Test func testSignSignsSignedMessage() async throws {
        let keychain = keychain(signingAs: counterpartyKey)
        let proposes = MockProposeRepository()
        let useCase = SignProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)

        try await useCase.execute(propose: unsignedPropose(), identity: keychain.identity, serverURLs: [])

        let timestamp = try #require(proposes.updatedPropose?.counterpartySignTimestamp)
        let signed = try #require(keychain.signMessageCalledWithMessage)
        #expect(Data(signed.utf8) == Data(expected("signed", counterpartyKey, timestamp).utf8))
    }

    private func signedPropose() -> Propose {
        Propose(
            id: proposeID, spaceID: UUID(), message: message,
            creatorPublicKey: creatorKey, creatorSignature: "creatorSig",
            counterpartyPublicKey: counterpartyKey,
            counterpartySignSignature: "cpSign", counterpartySignTimestamp: signTS,
            createdAt: createdAt, updatedAt: createdAt
        )
    }

    @Test(arguments: [true, false])
    func testHonorSignsHonoredMessage(asCreator: Bool) async throws {
        let key = asCreator ? creatorKey : counterpartyKey
        let keychain = keychain(signingAs: key)
        let proposes = MockProposeRepository()
        let useCase = HonorProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)

        try await useCase.execute(propose: signedPropose(), identity: keychain.identity, serverURLs: [])

        let saved = try #require(proposes.updatedPropose)
        let timestamp = try #require(asCreator ? saved.creatorHonorTimestamp : saved.counterpartyHonorTimestamp)
        let signed = try #require(keychain.signMessageCalledWithMessage)
        #expect(Data(signed.utf8) == Data(expected("honored", key, timestamp).utf8))
        #expect(keychain.verifySignatureCalledWithMessages.isEmpty)
    }

    @Test(arguments: [true, false])
    func testPartSignsPartedMessage(asCreator: Bool) async throws {
        let key = asCreator ? creatorKey : counterpartyKey
        let keychain = keychain(signingAs: key)
        let proposes = MockProposeRepository()
        let useCase = PartProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)

        try await useCase.execute(propose: signedPropose(), identity: keychain.identity, serverURLs: [])

        let saved = try #require(proposes.updatedPropose)
        let timestamp = try #require(asCreator ? saved.creatorPartTimestamp : saved.counterpartyPartTimestamp)
        let signed = try #require(keychain.signMessageCalledWithMessage)
        #expect(Data(signed.utf8) == Data(expected("parted", key, timestamp).utf8))
    }

    @Test(arguments: [true, false])
    func testDissolveSignsDissolvedMessage(asCreator: Bool) async throws {
        let key = asCreator ? creatorKey : counterpartyKey
        let keychain = keychain(signingAs: key)
        let proposes = MockProposeRepository()
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)

        try await useCase.execute(propose: unsignedPropose(), identity: keychain.identity, serverURLs: [])

        let saved = try #require(proposes.updatedPropose)
        let timestamp = try #require(asCreator ? saved.creatorDissolveTimestamp : saved.counterpartyDissolveTimestamp)
        let signed = try #require(keychain.signMessageCalledWithMessage)
        #expect(Data(signed.utf8) == Data(expected("dissolved", key, timestamp).utf8))
    }

    // MARK: - Builder

    @Test func testProposedSortsCounterpartyKeys() {
        let signed = SignedMessage.proposed(
            proposeID: proposeID,
            contentHash: contentHash,
            creatorPublicKey: "creatorKey",
            counterpartyPublicKeys: ["keyB", "keyA"],
            createdAt: createdAt
        )

        let expected = "proposed.6F9619FF-8B86-4D01-B42D-00C04FC964FF"
            + "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
            + "creatorKeykeyAkeyB2026-09-17T06:00:00.123Z"
        #expect(signed == Data(expected.utf8))
    }

    // MARK: - Verifying

    @Test func testImportVerifiesEveryMessage() throws {
        let keychain = MockKeychainRepository()
        let useCase = ImportProposeUseCaseImpl(proposeRepository: MockProposeRepository(), keychainRepository: keychain)

        try useCase.execute(propose: fullySignedPropose(), spaceID: UUID())

        #expect(bytes(keychain.verifySignatureCalledWithMessages) == bytes([
            proposed,
            expected("signed", counterpartyKey, signTS),
            expected("honored", counterpartyKey, cpHonorTS),
            expected("parted", counterpartyKey, cpPartTS),
            expected("honored", creatorKey, crHonorTS),
            expected("parted", creatorKey, crPartTS),
            expected("dissolved", creatorKey, crDissolveTS),
            expected("dissolved", counterpartyKey, cpDissolveTS),
        ]))
    }

    /// The stored creator's signature is verified again for v2 only.
    @Test func testImportIntoAStoredProposeVerifiesOnlyTheFile() throws {
        let keychain = MockKeychainRepository()
        let proposes = MockProposeRepository()
        proposes.fetchByIDResult = unsignedPropose()
        let useCase = ImportProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: keychain)

        try useCase.execute(propose: unsignedPropose(), spaceID: UUID())

        #expect(proposes.updateCalled)
        #expect(bytes(keychain.verifySignatureCalledWithMessages) == bytes([proposed]))
    }

    @Test func testMergeVerifiesEveryServerMessage() throws {
        let keychain = MockKeychainRepository()
        let proposes = MockProposeRepository()
        proposes.fetchByIDResult = unsignedPropose()
        let useCase = MergeServerSignaturesIntoLocalProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: keychain)

        try useCase.execute(propose: unsignedPropose(), serverPropose: fullServerPropose())

        #expect(bytes(keychain.verifySignatureCalledWithMessages) == bytes([
            expected("signed", counterpartyKey, signTS),
            expected("honored", counterpartyKey, cpHonorTS),
            expected("parted", counterpartyKey, cpPartTS),
            expected("dissolved", counterpartyKey, cpDissolveTS),
            expected("honored", creatorKey, crHonorTS),
            expected("parted", creatorKey, crPartTS),
            expected("dissolved", creatorKey, crDissolveTS),
        ]))
    }

    @Test(arguments: [true, false])
    func testServerStatusCheckVerifiesMessages(asCreator: Bool) async throws {
        let keychain = MockKeychainRepository()
        let client = MockProposeAPIClient()
        client.getProposeResult = fullServerPropose()
        let useCase = CheckProposeServerStatusUseCaseImpl(keychainRepository: keychain, apiClient: client)
        let key = asCreator ? creatorKey : counterpartyKey

        _ = try await useCase.execute(propose: unsignedPropose(), serverURLs: ["https://example.com"], myPublicKey: key)

        #expect(bytes(keychain.verifySignatureCalledWithMessages) == bytes([
            expected("signed", counterpartyKey, signTS),
            expected("honored", key, asCreator ? crHonorTS : cpHonorTS),
            expected("parted", key, asCreator ? crPartTS : cpPartTS),
        ]))
    }

    @Test func testVerifiedLocalStatusVerifiesMessages() {
        var messages: [Data] = []

        // Accepting only the creator's honor makes the counterparty's honor get checked too,
        // and no status is reached early, so every lifecycle message is built.
        _ = fullySignedPropose().verifiedLocalStatus { signature, message, _ in
            messages.append(message)
            return signature == "crHonor"
        }

        #expect(messages == bytes([
            expected("dissolved", creatorKey, crDissolveTS),
            expected("dissolved", counterpartyKey, cpDissolveTS),
            expected("honored", creatorKey, crHonorTS),
            expected("honored", counterpartyKey, cpHonorTS),
            expected("parted", creatorKey, crPartTS),
            expected("parted", counterpartyKey, cpPartTS),
            expected("signed", counterpartyKey, signTS),
        ]))
    }
}
