//
//  TaggedRepositoryTests.swift
//  WevoTests
//

import Foundation
import SwiftData
import Testing
@testable import Wevo

/// The repositories for suites other than P-256 (Decision 0009).
///
/// Records of a suite that no version knows are written directly to the store, as sync would. The
/// tests of a suite that can be used are skipped until #154 adds one.
struct TaggedRepositoryTests {
    nonisolated private static let hasSuite = SignatureSuiteID(rawValue: "mldsa65-v1") != nil
    nonisolated private static let keys = SignedMessageV2Vectors.shared.keys.map(\.publicKey)

    private let container: ModelContainer
    private let proposes: TaggedProposeRepository
    private let contacts: TaggedContactRepository
    private let createdAt = Date(timeIntervalSince1970: 1_700_000_000)

    init() throws {
        // Mirroring must stay off: .automatic picks up the test host's iCloud entitlement and
        // attaches a CloudKit delegate that aborts the process from a background thread.
        container = try ModelContainer(
            for: WevoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        proposes = TaggedProposeRepository(modelContext: container.mainContext)
        contacts = TaggedContactRepository(modelContext: container.mainContext)
    }

    /// Every string is its own name, so that a swapped pair fails too.
    private func insertUnknownPropose(id: UUID = UUID(), spaceID: UUID = UUID(), createdAt: Date? = nil) throws {
        container.mainContext.insert(TaggedPropose(
            id: id, suiteID: "future-v1", message: "message", payloadHash: "payloadHash", spaceID: spaceID,
            creatorPublicKey: "creatorPublicKey", creatorSignature: "creatorSignature",
            counterpartyPublicKey: "counterpartyPublicKey",
            counterpartySignSignature: "counterpartySignSignature", counterpartySignTimestamp: "counterpartySignTimestamp",
            counterpartyHonorSignature: "counterpartyHonorSignature", counterpartyHonorTimestamp: "counterpartyHonorTimestamp",
            counterpartyPartSignature: "counterpartyPartSignature", counterpartyPartTimestamp: "counterpartyPartTimestamp",
            creatorHonorSignature: "creatorHonorSignature", creatorHonorTimestamp: "creatorHonorTimestamp",
            creatorPartSignature: "creatorPartSignature", creatorPartTimestamp: "creatorPartTimestamp",
            creatorDissolveSignature: "creatorDissolveSignature", creatorDissolveTimestamp: "creatorDissolveTimestamp",
            counterpartyDissolveSignature: "counterpartyDissolveSignature",
            counterpartyDissolveTimestamp: "counterpartyDissolveTimestamp",
            signatureVersion: 9, createdAt: createdAt ?? self.createdAt, updatedAt: self.createdAt
        ))
        try container.mainContext.save()
    }

    private func propose(id: UUID = UUID(), signature: String? = nil) -> Propose {
        Propose(
            id: id, spaceID: UUID(), message: "message",
            creatorPublicKey: Self.keys[0], creatorSignature: "creatorSignature", counterpartyPublicKey: Self.keys[1],
            counterpartySignSignature: signature, counterpartySignTimestamp: signature.map { _ in "timestamp" },
            signatureVersion: 2, createdAt: createdAt, updatedAt: createdAt
        )
    }

    // MARK: - Unknown suite

    @Test func testUnknownProposeIsReadAsStored() throws {
        let id = UUID(), spaceID = UUID()
        try insertUnknownPropose(id: id, spaceID: spaceID)

        let propose = try proposes.fetch(by: id)

        #expect(propose.isReadOnly)
        #expect(propose.isTagged)
        #expect(propose.id == id)
        #expect(propose.spaceID == spaceID)
        #expect(propose.message == "message")
        // Not computed from the message again.
        #expect(propose.payloadHash == "payloadHash")
        #expect(propose.creatorPublicKey == "creatorPublicKey")
        #expect(propose.creatorSignature == "creatorSignature")
        #expect(propose.counterpartyPublicKey == "counterpartyPublicKey")
        #expect(propose.counterpartySignSignature == "counterpartySignSignature")
        #expect(propose.counterpartySignTimestamp == "counterpartySignTimestamp")
        #expect(propose.counterpartyHonorSignature == "counterpartyHonorSignature")
        #expect(propose.counterpartyHonorTimestamp == "counterpartyHonorTimestamp")
        #expect(propose.counterpartyPartSignature == "counterpartyPartSignature")
        #expect(propose.counterpartyPartTimestamp == "counterpartyPartTimestamp")
        #expect(propose.creatorHonorSignature == "creatorHonorSignature")
        #expect(propose.creatorHonorTimestamp == "creatorHonorTimestamp")
        #expect(propose.creatorPartSignature == "creatorPartSignature")
        #expect(propose.creatorPartTimestamp == "creatorPartTimestamp")
        #expect(propose.creatorDissolveSignature == "creatorDissolveSignature")
        #expect(propose.creatorDissolveTimestamp == "creatorDissolveTimestamp")
        #expect(propose.counterpartyDissolveSignature == "counterpartyDissolveSignature")
        #expect(propose.counterpartyDissolveTimestamp == "counterpartyDissolveTimestamp")
        #expect(propose.signatureVersion == 9)
        #expect(propose.createdAt == createdAt)
        #expect(propose.updatedAt == createdAt)
    }

    @Test func testUnknownProposeCannotBeUpdatedButCanBeDeleted() throws {
        let id = UUID()
        try insertUnknownPropose(id: id)

        #expect(throws: ReadOnlyRecordError.cannotVerify) { try proposes.update(propose(id: id, signature: "new")) }
        let stored = try #require(try container.mainContext.fetch(FetchDescriptor<TaggedPropose>()).first)
        #expect(stored.counterpartySignSignature == "counterpartySignSignature")
        #expect(stored.updatedAt == createdAt)

        try proposes.delete(propose(id: id))
        #expect(try proposes.fetchAll().isEmpty)
    }

    @Test func testUnknownContactCannotBeUpdatedButCanBeDeleted() throws {
        let id = UUID()
        container.mainContext.insert(TaggedContact(
            id: id, suiteID: "future-v1", nickname: "Alice", publicKey: "future key", createdAt: createdAt
        ))
        try container.mainContext.save()

        let contact = try contacts.fetch(by: id)
        #expect(contact.isReadOnly)
        #expect(contact.isTagged)
        #expect(contact.nickname == "Alice")
        #expect(contact.publicKey == "future key")
        #expect(contact.createdAt == createdAt)

        #expect(throws: ReadOnlyRecordError.cannotVerify) {
            try contacts.update(Contact(id: id, nickname: "Bob", publicKey: "future key", createdAt: createdAt))
        }
        #expect(try contacts.fetch(by: id).nickname == "Alice")

        try contacts.delete(contact)
        #expect(try contacts.fetchAll().isEmpty)
    }

    /// P-256 is never tagged, so a record that says it is must not be used as one.
    @Test func testTaggedP256IsReadOnly() throws {
        container.mainContext.insert(TaggedContact(
            id: UUID(), suiteID: "p256-v1", nickname: "Alice", publicKey: testKey("alice"), createdAt: createdAt
        ))
        container.mainContext.insert(TaggedPropose(
            id: UUID(), suiteID: "p256-v1", message: "message", payloadHash: "message".sha256HashedString, spaceID: UUID(),
            creatorPublicKey: testKey("alice"), creatorSignature: "sig", counterpartyPublicKey: testKey("bob"),
            signatureVersion: 1, createdAt: createdAt, updatedAt: createdAt
        ))
        try container.mainContext.save()

        #expect(try contacts.fetchAll().map(\.isReadOnly) == [true])
        #expect(try proposes.fetchAll().map(\.isReadOnly) == [true])
    }

    @Test func testRefusesToCreateP256Records() throws {
        #expect(throws: (any Error).self) {
            try proposes.create(
                Propose(
                    id: UUID(), spaceID: UUID(), message: "message", creatorPublicKey: testKey("alice"),
                    creatorSignature: "sig", counterpartyPublicKey: testKey("bob"), createdAt: .now, updatedAt: .now
                ),
                spaceID: UUID()
            )
        }
        #expect(throws: ContactPublicKeyError.unusable) {
            try contacts.create(Contact(id: UUID(), nickname: "Alice", publicKey: testKey("alice"), createdAt: .now))
        }
        #expect(try proposes.fetchAll().isEmpty)
        #expect(try contacts.fetchAll().isEmpty)
    }

    // MARK: - Lists

    @Test func testProposesAreFilteredAndSorted() throws {
        let spaceID = UUID(), otherSpaceID = UUID()
        let old = UUID(), new = UUID(), other = UUID()
        try insertUnknownPropose(id: old, spaceID: spaceID, createdAt: createdAt)
        try insertUnknownPropose(id: new, spaceID: spaceID, createdAt: createdAt + 2)
        try insertUnknownPropose(id: other, spaceID: otherSpaceID, createdAt: createdAt + 1)

        #expect(try proposes.fetchAll().map(\.id) == [new, other, old])
        #expect(try proposes.fetchAll(for: spaceID).map(\.id) == [new, old])
        #expect(try proposes.fetchAllOrphaned(validSpaceIDs: [spaceID]).map(\.id) == [other])

        try proposes.deleteAll(for: spaceID)
        #expect(try proposes.fetchAll().map(\.id) == [other])
    }

    @Test func testMissingRecordsAreReportedAsNotFound() {
        let id = UUID()
        for operation in [{ _ = try proposes.fetch(by: id) }, { try proposes.update(propose(id: id)) }, { try proposes.delete(propose(id: id)) }] {
            let error = #expect(throws: ProposeRepositoryError.self) { try operation() }
            guard case .proposeNotFound(id) = error else { Issue.record("\(String(describing: error))"); continue }
        }
        let error = #expect(throws: ContactRepositoryError.self) { try contacts.fetch(by: id) }
        guard case .contactNotFound(id) = error else { Issue.record("\(String(describing: error))"); return }
    }

    // MARK: - A suite that can be used

    @Test(.enabled(if: hasSuite, "Needs the suite of #154"))
    func testUsableProposeIsStoredAndOnlyItsSignaturesChange() throws {
        let original = propose()
        try proposes.create(original, spaceID: original.spaceID)

        let stored = try #require(try container.mainContext.fetch(FetchDescriptor<TaggedPropose>()).first)
        #expect(stored.suiteID == "mldsa65-v1")
        #expect(stored.signatureVersion == 2)
        #expect(try !proposes.fetch(by: original.id).isReadOnly)

        try proposes.update(Propose(
            id: original.id, spaceID: UUID(), message: "other",
            creatorPublicKey: "other", creatorSignature: "other", counterpartyPublicKey: "other",
            counterpartySignSignature: "sig", counterpartySignTimestamp: "timestamp",
            signatureVersion: 1, createdAt: .now, updatedAt: .now
        ))

        let updated = try proposes.fetch(by: original.id)
        #expect(updated.counterpartySignSignature == "sig")
        #expect(updated.counterpartySignTimestamp == "timestamp")
        #expect(updated.updatedAt > original.updatedAt)
        #expect(updated.spaceID == original.spaceID)
        #expect(updated.message == original.message)
        #expect(updated.payloadHash == original.payloadHash)
        #expect(updated.creatorPublicKey == original.creatorPublicKey)
        #expect(updated.creatorSignature == original.creatorSignature)
        #expect(updated.counterpartyPublicKey == original.counterpartyPublicKey)
        #expect(updated.signatureVersion == 2)
        #expect(updated.createdAt == original.createdAt)
        #expect(!updated.isReadOnly)
    }

    @Test(.enabled(if: hasSuite, "Needs the suite of #154"), arguments: [
        { $0.suiteID = "" },
        { $0.suiteID = "p256-v1" },
        { $0.signatureVersion = 0 },
        { $0.signatureVersion = 1 },
        { $0.signatureVersion = 3 },
        { $0.message = "tampered" },
        { $0.payloadHash = "tampered" },
        { $0.creatorPublicKey = P256KeyVector.jwk },
        { $0.counterpartyPublicKey = P256KeyVector.jwk },
    ] as [@MainActor @Sendable (TaggedPropose) -> Void])
    func testProposeThatDoesNotFitItselfIsReadOnly(change: @MainActor @Sendable (TaggedPropose) -> Void) throws {
        let original = propose()
        try proposes.create(original, spaceID: original.spaceID)
        change(try #require(try container.mainContext.fetch(FetchDescriptor<TaggedPropose>()).first))
        try container.mainContext.save()

        #expect(try proposes.fetch(by: original.id).isReadOnly)
    }

    @Test(.enabled(if: hasSuite, "Needs the suite of #154"))
    func testUsableContactCanBeChangedToAKeyOfTheSameSuiteOnly() throws {
        let id = UUID()
        try contacts.create(Contact(id: id, nickname: "Alice", publicKey: Self.keys[0], createdAt: createdAt))
        #expect(try !contacts.fetch(by: id).isReadOnly)

        try contacts.update(Contact(id: id, nickname: "Bob", publicKey: Self.keys[1], createdAt: createdAt))
        #expect(throws: ContactPublicKeyError.unusable) {
            try contacts.update(Contact(id: id, nickname: "Carol", publicKey: testKey("carol"), createdAt: createdAt))
        }

        let contact = try contacts.fetch(by: id)
        #expect(contact.nickname == "Bob")
        #expect(contact.publicKey == Self.keys[1])
    }
}
