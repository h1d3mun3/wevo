//
//  ReadOnlyRecordTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// A record that this version cannot verify can be shown and deleted, and nothing else.
///
/// Every record here is otherwise a valid P-256 one, so only `isReadOnly` can be why it is refused.
struct ReadOnlyRecordTests {
    private let creatorKey = testKey("creator")
    private let counterpartyKey = testKey("counterparty")
    private let servers = ["https://example.com"]

    private func propose(signed: Bool = false, isReadOnly: Bool = true) -> Propose {
        Propose(
            id: UUID(), spaceID: UUID(), message: "message",
            creatorPublicKey: creatorKey, creatorSignature: "creatorSig", counterpartyPublicKey: counterpartyKey,
            counterpartySignSignature: signed ? "sig" : nil,
            counterpartySignTimestamp: signed ? "2026-12-30T00:00:00.000Z" : nil,
            createdAt: .now, updatedAt: .now, isReadOnly: isReadOnly
        )
    }

    // MARK: - Propose

    @Test func testStoredHashIsKept() {
        let propose = Propose(
            id: UUID(), spaceID: UUID(), message: "message", payloadHash: "stored",
            creatorPublicKey: creatorKey, creatorSignature: "creatorSig", counterpartyPublicKey: counterpartyKey,
            createdAt: .now, updatedAt: .now
        )
        #expect(propose.payloadHash == "stored")
        #expect(self.propose().payloadHash == "message".sha256HashedString)
    }

    @Test func testStatusIsNeverVerified() {
        #expect(propose(signed: true, isReadOnly: false).verifiedLocalStatus { _, _, _ in true } == .signed)
        #expect(propose(signed: true).verifiedLocalStatus { _, _, _ in true } == .proposed)
    }

    @Test func testNoOperationChangesAPropose() async throws {
        let proposes = MockProposeRepository()
        let client = MockProposeAPIClient()

        func expectRefused(_ propose: Propose, as publicKey: String, _ operation: (Propose, MockKeychainRepository) async throws -> Void) async {
            let keychain = MockKeychainRepository()
            keychain.getIdentityResult = Identity(id: UUID(), nickname: "Me", publicKey: publicKey)
            proposes.fetchByIDResult = propose
            await #expect(throws: ReadOnlyRecordError.cannotVerify) { try await operation(propose, keychain) }
            #expect(keychain.signMessageCalledWithMessage == nil)
        }

        await expectRefused(propose(), as: counterpartyKey) {
            try await SignProposeUseCaseImpl(keychainRepository: $1, proposeRepository: proposes, apiClient: client)
                .execute(propose: $0, identityID: UUID(), serverURLs: servers)
        }
        await expectRefused(propose(), as: creatorKey) {
            try await DissolveProposeUseCaseImpl(keychainRepository: $1, proposeRepository: proposes, apiClient: client)
                .execute(propose: $0, identityID: UUID(), serverURLs: servers)
        }
        await expectRefused(propose(signed: true), as: creatorKey) {
            try await HonorProposeUseCaseImpl(keychainRepository: $1, proposeRepository: proposes, apiClient: client)
                .execute(propose: $0, identityID: UUID(), serverURLs: servers)
        }
        await expectRefused(propose(signed: true), as: creatorKey) {
            try await PartProposeUseCaseImpl(keychainRepository: $1, proposeRepository: proposes, apiClient: client)
                .execute(propose: $0, identityID: UUID(), serverURLs: servers)
        }
        await expectRefused(propose(), as: creatorKey) {
            let server = HashedPropose(
                id: $0.id, contentHash: $0.payloadHash, creatorPublicKey: creatorKey, creatorSignature: "creatorSig",
                counterparties: [ProposeCounterparty(publicKey: counterpartyKey)], createdAt: $0.createdAt, updatedAt: $0.updatedAt
            )
            try MergeServerSignaturesIntoLocalProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: $1)
                .execute(proposeID: $0.id, serverPropose: server)
        }
        #expect(proposes.updatedPropose == nil)
    }

    @Test func testProposeIsNeitherSentNorExported() async {
        let propose = propose(signed: true)
        let client = MockProposeAPIClient()
        let space = Space(
            id: UUID(), name: "Space", urls: servers, defaultIdentityID: nil, orderIndex: 0, createdAt: .now, updatedAt: .now
        )

        await #expect(throws: ReadOnlyRecordError.cannotVerify) {
            try await ResendProposeToServerUseCaseImpl(apiClient: client).execute(propose: propose, serverURLs: servers)
        }
        await #expect(throws: ReadOnlyRecordError.cannotVerify) {
            try await ResendMissingLocalSignaturesToServerUseCaseImpl(apiClient: client)
                .execute(propose: propose, identityPublicKey: counterpartyKey, serverURLs: servers)
        }
        #expect(throws: ReadOnlyRecordError.cannotVerify) {
            try ExportProposeUseCaseImpl().execute(propose: propose, space: space)
        }
        #expect(!client.createProposeCalled)
        #expect(client.getProposeCalledWithID == nil)
    }

    /// The file format has not changed, and a file cannot make a propose read-only.
    @Test func testReadOnlyIsNotPartOfTheFile() throws {
        let full = Propose(
            id: UUID(), spaceID: UUID(), message: "message",
            creatorPublicKey: creatorKey, creatorSignature: "s", counterpartyPublicKey: counterpartyKey,
            counterpartySignSignature: "s", counterpartySignTimestamp: "t",
            counterpartyHonorSignature: "s", counterpartyHonorTimestamp: "t",
            counterpartyPartSignature: "s", counterpartyPartTimestamp: "t",
            creatorHonorSignature: "s", creatorHonorTimestamp: "t",
            creatorPartSignature: "s", creatorPartTimestamp: "t",
            creatorDissolveSignature: "s", creatorDissolveTimestamp: "t",
            counterpartyDissolveSignature: "s", counterpartyDissolveTimestamp: "t",
            createdAt: .now, updatedAt: .now, isReadOnly: true, isTagged: true
        )
        let data = try JSONEncoder().encode(full)
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == [
            "id", "spaceID", "message", "payloadHash", "createdAt", "updatedAt",
            "creatorPublicKey", "creatorSignature", "counterpartyPublicKey",
            "counterpartySignSignature", "counterpartySignTimestamp",
            "counterpartyHonorSignature", "counterpartyHonorTimestamp",
            "counterpartyPartSignature", "counterpartyPartTimestamp",
            "creatorHonorSignature", "creatorHonorTimestamp",
            "creatorPartSignature", "creatorPartTimestamp",
            "creatorDissolveSignature", "creatorDissolveTimestamp",
            "counterpartyDissolveSignature", "counterpartyDissolveTimestamp",
            "signatureVersion",
        ])

        json["isReadOnly"] = true
        json["isTagged"] = true
        let decoded = try JSONDecoder().decode(Propose.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!decoded.isReadOnly)
        #expect(!decoded.isTagged)
    }

    // MARK: - Contact and identity

    @Test func testContactCannotBeEdited() {
        let contacts = MockContactRepository()
        contacts.fetchByIDResult = Contact(
            id: UUID(), nickname: "Alice", publicKey: creatorKey, createdAt: .now, isReadOnly: true
        )
        let useCase = EditContactUseCaseImpl(
            contactRepository: contacts, getContactUseCase: GetContactUseCaseImpl(contactRepository: contacts)
        )
        #expect(throws: ReadOnlyRecordError.cannotVerify) {
            try useCase.execute(id: UUID(), nickname: "Bob", publicKey: creatorKey)
        }
        #expect(!contacts.updateCalled)
    }

    /// Files of version 1 are read as P-256 by every release.
    @Test func testRecordsOfAnotherSuiteAreNotWrittenToFilesYet() {
        let keys = SignedMessageV2Vectors.shared.keys.map(\.publicKey)
        let propose = Propose(
            id: UUID(), spaceID: UUID(), message: "message", creatorPublicKey: keys[0], creatorSignature: "sig",
            counterpartyPublicKey: keys[1], signatureVersion: 2, createdAt: .now, updatedAt: .now, isTagged: true
        )
        let space = Space(
            id: UUID(), name: "Space", url: "", defaultIdentityID: nil, orderIndex: 0, createdAt: .now, updatedAt: .now
        )
        #expect(throws: SignedMessageLayout.Unsupported.notAvailable) {
            try ExportProposeUseCaseImpl().execute(propose: propose, space: space)
        }
        let identity = Identity(id: UUID(), nickname: "Me", publicKey: keys[0], isTagged: true)
        #expect(throws: PrivateKeyMaterial.UntaggedStorageError.notP256) {
            try ExportIdentityAsContactUseCaseImpl().execute(identity: identity)
        }
    }

    @Test func testIdentityCannotBeExported() throws {
        let keychain = MockKeychainRepository()
        keychain.getPrivateKeyResult = try .make(.p256V1)
        let identity = Identity(id: UUID(), nickname: "Me", publicKey: creatorKey, isReadOnly: true)

        #expect(throws: ReadOnlyRecordError.cannotVerify) {
            try ExportIdentityUseCaseImpl(keychainRepository: keychain).execute(identity: identity, passphrase: "correct horse battery")
        }
        #expect(throws: ReadOnlyRecordError.cannotVerify) {
            try ExportIdentityAsContactUseCaseImpl().execute(identity: identity)
        }
    }
}
