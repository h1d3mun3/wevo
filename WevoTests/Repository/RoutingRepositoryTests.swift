//
//  RoutingRepositoryTests.swift
//  WevoTests
//

import Foundation
import SwiftData
import Testing
@testable import Wevo

/// P-256 records go where every release reads them, and nothing else ever does (Decision 0009).
/// Uses the repositories as the app puts them together.
struct RoutingRepositoryTests {
    nonisolated private static let mldsaKeys = SignedMessageV2Vectors.shared.keys.map(\.publicKey)

    private let container: ModelContainer
    private let proposes: ProposeRepository
    private let contacts: ContactRepository
    private let createdAt = Date(timeIntervalSince1970: 1_700_000_000)

    init() throws {
        // Mirroring must stay off: .automatic picks up the test host's iCloud entitlement and
        // attaches a CloudKit delegate that aborts the process from a background thread.
        container = try ModelContainer(
            for: WevoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let dependencies = AppDependencyContainer(modelContext: container.mainContext)
        proposes = dependencies.proposeRepository
        contacts = dependencies.contactRepository
    }

    private func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        try container.mainContext.fetchCount(FetchDescriptor<T>())
    }

    private func propose(
        id: UUID = UUID(), spaceID: UUID = UUID(), keys: [String] = [testKey("alice"), testKey("bob")],
        version: Int = 1, signature: String? = nil, createdAt: Date? = nil, isTagged: Bool = false
    ) -> Propose {
        Propose(
            id: id, spaceID: spaceID, message: "message",
            creatorPublicKey: keys[0], creatorSignature: "sig", counterpartyPublicKey: keys[1],
            counterpartySignSignature: signature, counterpartySignTimestamp: signature.map { _ in "timestamp" },
            signatureVersion: version, createdAt: createdAt ?? self.createdAt, updatedAt: self.createdAt,
            isTagged: isTagged
        )
    }

    /// Stored directly, as sync would.
    private func insertUnknownPropose(id: UUID, spaceID: UUID, createdAt: Date) throws {
        container.mainContext.insert(TaggedPropose(
            id: id, suiteID: "future-v1", message: "message", payloadHash: "hash", spaceID: spaceID,
            creatorPublicKey: "creator", creatorSignature: "sig", counterpartyPublicKey: "counterparty",
            signatureVersion: 9, createdAt: createdAt, updatedAt: createdAt
        ))
        try container.mainContext.save()
    }

    private func insertUnknownContact(id: UUID, createdAt: Date) throws {
        container.mainContext.insert(TaggedContact(
            id: id, suiteID: "future-v1", nickname: "Future", publicKey: "future key", createdAt: createdAt
        ))
        try container.mainContext.save()
    }

    // MARK: - Propose

    @Test func testP256ProposeIsStoredForEveryRelease() throws {
        let propose = propose()
        try proposes.create(propose, spaceID: propose.spaceID)
        try proposes.update(self.propose(id: propose.id, signature: "sig"))

        #expect(try count(ProposeSwiftData.self) == 1)
        #expect(try count(TaggedPropose.self) == 0)
        let fetched = try proposes.fetch(by: propose.id)
        #expect(fetched.counterpartySignSignature == "sig")
        #expect(!fetched.isReadOnly)
    }

    @Test(arguments: [
        (1, [testKey("alice"), mldsaKeys[1]]),
        (1, [mldsaKeys[0], mldsaKeys[1]]),
        (2, [testKey("alice"), testKey("bob")]),
        (2, [mldsaKeys[0], testKey("bob")]),
        (3, [mldsaKeys[0], mldsaKeys[1]]),
        (1, ["not a key", testKey("bob")]),
    ])
    func testProposeThatFitsNeitherPlaceIsRefused(version: Int, keys: [String]) throws {
        #expect(throws: SignedMessageLayout.Unsupported.self) {
            try proposes.create(propose(keys: keys, version: version), spaceID: UUID())
        }
        #expect(try proposes.fetchAll().isEmpty)
    }

    @Test func testProposesAreListedTogether() throws {
        let spaceID = UUID(), otherSpaceID = UUID()
        let old = UUID(), middle = UUID(), new = UUID(), other = UUID()
        for (id, space, seconds) in [(old, spaceID, 0.0), (new, spaceID, 2), (other, otherSpaceID, 3)] {
            try proposes.create(propose(id: id, spaceID: space, createdAt: createdAt + seconds), spaceID: space)
        }
        try insertUnknownPropose(id: middle, spaceID: spaceID, createdAt: createdAt + 1)

        #expect(try proposes.fetchAll().map(\.id) == [other, new, middle, old])
        #expect(try proposes.fetchAll(for: spaceID).map(\.id) == [new, middle, old])
        #expect(try proposes.fetchAllOrphaned(validSpaceIDs: [otherSpaceID]).map(\.id) == [new, middle, old])

        try proposes.deleteAll(for: spaceID)
        #expect(try proposes.fetchAll().map(\.id) == [other])
    }

    @Test func testUnknownProposeIsFoundRefusedAndDeleted() throws {
        let id = UUID()
        try insertUnknownPropose(id: id, spaceID: UUID(), createdAt: createdAt)

        #expect(try proposes.fetch(by: id).isReadOnly)
        #expect(throws: ReadOnlyRecordError.cannotVerify) { try proposes.update(proposes.fetch(by: id)) }
        try proposes.delete(proposes.fetch(by: id))
        #expect(try count(TaggedPropose.self) == 0)
    }

    /// Sync can bring together one ID that two devices used for different kinds.
    @Test(arguments: [false, true])
    func testDeleteLeavesTheOtherKindWithTheSameID(isTagged: Bool) throws {
        let id = UUID()
        try proposes.create(propose(id: id), spaceID: UUID())
        try contacts.create(Contact(id: id, nickname: "Alice", publicKey: testKey("alice"), createdAt: createdAt))
        try insertUnknownPropose(id: id, spaceID: UUID(), createdAt: createdAt)
        try insertUnknownContact(id: id, createdAt: createdAt)

        let propose = try #require(try proposes.fetchAll().first { $0.isTagged == isTagged })
        let contact = try #require(try contacts.fetchAll().first { $0.isTagged == isTagged })
        try proposes.delete(propose)
        try contacts.delete(contact)

        #expect(try proposes.fetchAll().map(\.isTagged) == [!isTagged])
        #expect(try contacts.fetchAll().map(\.isTagged) == [!isTagged])
        // One that is already gone does not take the other with it.
        #expect(throws: ProposeRepositoryError.self) { try proposes.delete(propose) }
        #expect(throws: ContactRepositoryError.self) { try contacts.delete(contact) }
        #expect(try proposes.fetchAll().count == 1)
        #expect(try contacts.fetchAll().count == 1)
    }

    @Test func testUpdateAndFetchLatestUseTheKindOfThePropose() throws {
        let id = UUID()
        try proposes.create(propose(id: id), spaceID: UUID())
        try insertUnknownPropose(id: id, spaceID: UUID(), createdAt: createdAt)
        let all = try proposes.fetchAll()
        var p256 = try #require(all.first { !$0.isTagged })
        var tagged = try #require(all.first { $0.isTagged })

        #expect(try proposes.fetchLatest(of: p256).creatorPublicKey == p256.creatorPublicKey)
        #expect(try proposes.fetchLatest(of: tagged).creatorPublicKey == tagged.creatorPublicKey)

        // Refused, and not written to the P-256 one instead.
        tagged.counterpartySignSignature = "tagged"
        #expect(throws: ReadOnlyRecordError.cannotVerify) { try proposes.update(tagged) }
        #expect(try proposes.fetchLatest(of: p256).counterpartySignSignature == nil)

        p256.counterpartySignSignature = "p256"
        try proposes.update(p256)
        #expect(try proposes.fetchLatest(of: p256).counterpartySignSignature == "p256")
        #expect(try proposes.fetchLatest(of: tagged).counterpartySignSignature == nil)

        // One that is gone is not looked for in the other place.
        try proposes.delete(p256)
        #expect(throws: ProposeRepositoryError.self) { try proposes.fetchLatest(of: p256) }
        #expect(throws: ProposeRepositoryError.self) { try proposes.update(p256) }
    }

    @Test func testIDOfATaggedProposeIsNotUsedAgain() throws {
        let id = UUID()
        try insertUnknownPropose(id: id, spaceID: UUID(), createdAt: createdAt)

        let error = #expect(throws: ProposeRepositoryError.self) { try proposes.create(propose(id: id), spaceID: UUID()) }
        guard case .alreadyExists(id) = error else { Issue.record("\(String(describing: error))"); return }
        #expect(try count(ProposeSwiftData.self) == 0)
    }

    @Test func testMissingRecordsAreReportedAsNotFound() {
        let id = UUID()
        let proposeError = #expect(throws: ProposeRepositoryError.self) { try proposes.fetch(by: id) }
        guard case .proposeNotFound(id) = proposeError else { Issue.record("\(String(describing: proposeError))"); return }
        let contactError = #expect(throws: ContactRepositoryError.self) { try contacts.fetch(by: id) }
        guard case .contactNotFound(id) = contactError else { Issue.record("\(String(describing: contactError))"); return }
    }

    @Test func testMLDSAProposeIsStoredApart() throws {
        let propose = propose(keys: Self.mldsaKeys, version: 2)
        try proposes.create(propose, spaceID: propose.spaceID)
        try proposes.update(self.propose(id: propose.id, keys: Self.mldsaKeys, version: 2, signature: "sig", isTagged: true))

        #expect(try count(ProposeSwiftData.self) == 0)
        #expect(try count(TaggedPropose.self) == 1)
        #expect(try proposes.fetch(by: propose.id).counterpartySignSignature == "sig")

        let p256 = self.propose()
        try proposes.create(p256, spaceID: p256.spaceID)
        #expect(throws: ProposeRepositoryError.self) {
            try proposes.create(self.propose(id: p256.id, keys: Self.mldsaKeys, version: 2), spaceID: UUID())
        }
        #expect(throws: ProposeRepositoryError.self) {
            try proposes.update(self.propose(id: p256.id, keys: Self.mldsaKeys, version: 2, signature: "sig", isTagged: true))
        }
        #expect(try proposes.fetch(by: p256.id).counterpartySignSignature == nil)
    }

    // MARK: - Contact

    @Test func testP256ContactIsStoredForEveryRelease() throws {
        let id = UUID()
        try contacts.create(Contact(id: id, nickname: "Alice", publicKey: testKey("alice"), createdAt: createdAt))
        try contacts.update(Contact(id: id, nickname: "Bob", publicKey: testKey("bob"), createdAt: createdAt))

        #expect(try count(ContactSwiftData.self) == 1)
        #expect(try count(TaggedContact.self) == 0)
        #expect(try contacts.fetch(by: id).nickname == "Bob")
        #expect(try contacts.fetch(by: id).publicKey == testKey("bob"))
    }

    @Test func testP256ContactCannotGetAKeyThatReleasesDoNotKnow() throws {
        let id = UUID()
        try contacts.create(Contact(id: id, nickname: "Alice", publicKey: testKey("alice"), createdAt: createdAt))
        for key in [Self.mldsaKeys[0], "not a key"] {
            #expect(throws: ContactPublicKeyError.unusable) {
                try contacts.update(Contact(id: id, nickname: "Alice", publicKey: key, createdAt: createdAt))
            }
        }
        #expect(throws: ContactPublicKeyError.unusable) {
            try contacts.create(Contact(id: UUID(), nickname: "Bob", publicKey: "not a key", createdAt: createdAt))
        }
        #expect(try contacts.fetchAll().map(\.publicKey) == [testKey("alice")])
    }

    /// Releases took any text as a key (#170).
    @Test func testExistingContactWithAnUnusableKeyCanStillBeRenamed() throws {
        let id = UUID()
        container.mainContext.insert(ContactSwiftData(id: id, nickname: "Alice", publicKey: "any text", createdAt: createdAt))
        try container.mainContext.save()

        try contacts.update(Contact(id: id, nickname: "Bob", publicKey: "any text", createdAt: createdAt))

        let contact = try contacts.fetch(by: id)
        #expect(contact.nickname == "Bob")
        #expect(!contact.isReadOnly)
    }

    @Test func testContactsAreListedTogetherAndUnknownOnesCanBeDeleted() throws {
        let old = UUID(), middle = UUID(), new = UUID()
        for (id, seconds) in [(old, 0.0), (new, 2)] {
            try contacts.create(Contact(id: id, nickname: "Alice", publicKey: testKey("alice"), createdAt: createdAt + seconds))
        }
        try insertUnknownContact(id: middle, createdAt: createdAt + 1)

        #expect(try contacts.fetchAll().map(\.id) == [old, middle, new])
        #expect(try contacts.fetchAll().map(\.isReadOnly) == [false, true, false])
        #expect(throws: ReadOnlyRecordError.cannotVerify) {
            try contacts.update(Contact(id: middle, nickname: "Bob", publicKey: "future key", createdAt: createdAt, isTagged: true))
        }
        try contacts.delete(contacts.fetch(by: middle))
        #expect(try contacts.fetchAll().map(\.id) == [old, new])
    }

    /// Sync can bring together one ID that two devices used for different kinds.
    @Test(arguments: [false, true])
    func testEditingChangesOnlyTheChosenContact(isTagged: Bool) throws {
        let id = UUID()
        container.mainContext.insert(ContactSwiftData(id: id, nickname: "P-256", publicKey: testKey("alice"), createdAt: createdAt))
        container.mainContext.insert(TaggedContact(
            id: id, suiteID: "mldsa65-v1", nickname: "ML-DSA", publicKey: Self.mldsaKeys[0], createdAt: createdAt
        ))
        try container.mainContext.save()
        func stored(isTagged: Bool) throws -> Contact {
            try #require(try contacts.fetchAll().first { $0.isTagged == isTagged })
        }
        let chosen = try stored(isTagged: isTagged), other = try stored(isTagged: !isTagged)
        let getContact = GetContactUseCaseImpl(contactRepository: contacts)
        #expect(try getContact.execute(chosen).nickname == chosen.nickname)

        try EditContactUseCaseImpl(contactRepository: contacts, getContactUseCase: getContact)
            .execute(chosen, nickname: "New", publicKey: chosen.publicKey)

        #expect(try getContact.execute(chosen).nickname == "New")
        #expect(try stored(isTagged: isTagged).publicKey == chosen.publicKey)
        #expect(try stored(isTagged: !isTagged).nickname == other.nickname)
        #expect(try stored(isTagged: !isTagged).publicKey == other.publicKey)
    }

    @Test func testMLDSAContactIsStoredApart() throws {
        try contacts.create(Contact(id: UUID(), nickname: "Alice", publicKey: Self.mldsaKeys[0], createdAt: createdAt))
        #expect(try count(ContactSwiftData.self) == 0)
        #expect(try count(TaggedContact.self) == 1)
    }

    @Test func testEditingAnMLDSAContactKeepsItInItsStore() throws {
        let id = UUID()
        try contacts.create(Contact(id: id, nickname: "Alice", publicKey: Self.mldsaKeys[0], createdAt: createdAt))
        let useCase = EditContactUseCaseImpl(
            contactRepository: contacts, getContactUseCase: GetContactUseCaseImpl(contactRepository: contacts)
        )

        try useCase.execute(contacts.fetch(by: id), nickname: "Bob", publicKey: Self.mldsaKeys[1])
        #expect(throws: ContactPublicKeyError.anotherSuite) {
            try useCase.execute(contacts.fetch(by: id), nickname: "Carol", publicKey: testKey("carol"))
        }

        let contact = try contacts.fetch(by: id)
        #expect(contact.nickname == "Bob")
        #expect(contact.publicKey == Self.mldsaKeys[1])
        #expect(contact.isTagged && !contact.isReadOnly)
        #expect(try count(ContactSwiftData.self) == 0)
        #expect(try count(TaggedContact.self) == 1)
    }
}
