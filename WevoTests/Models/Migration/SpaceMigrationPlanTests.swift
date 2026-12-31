//
//  SpaceMigrationPlanTests.swift
//  WevoTests
//

import Testing
import Foundation
import SwiftData
@testable import Wevo

/// Exercises `SpaceMigrationPlan` against real on-disk stores.
///
/// These tests deliberately avoid `isStoredInMemoryOnly`: a lightweight + custom stage chain only
/// runs when SwiftData opens a store file whose recorded version identifier is older than the
/// schema it is asked for, and an in-memory store is always created fresh at the target version.
@Suite(.serialized)
struct SpaceMigrationPlanTests {

    // MARK: - Store helpers

    /// Runs `body` against a store URL inside a directory unique to this test, removed afterwards.
    private func withTemporaryStore(_ body: (URL) throws -> Void) throws {
        let directory = URL.temporaryDirectory.appending(
            path: "SpaceMigrationPlanTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory.appending(path: "Wevo.store", directoryHint: .notDirectory))
    }

    /// Mirroring must stay off: `.automatic` picks up the test host's iCloud entitlement and
    /// attaches a CloudKit delegate that aborts the process from a background thread.
    private func configuration(url: URL, schema: Schema) -> ModelConfiguration {
        ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
    }

    /// Creates the store at `url` at the given historical schema version and closes it again, so
    /// the next open finds that version recorded on disk and runs the stages above it.
    /// The container is scoped to this call so ARC releases the store before we reopen it.
    private func seed(
        _ versionedSchema: any VersionedSchema.Type,
        at url: URL,
        insert: (ModelContext) throws -> Void
    ) throws {
        let schema = Schema(versionedSchema: versionedSchema)
        let container = try ModelContainer(
            for: schema,
            configurations: [configuration(url: url, schema: schema)]
        )
        let context = ModelContext(container)
        try insert(context)
        try context.save()
    }

    /// Opens the store at `url` through the full migration plan, exactly as the app does.
    private func openMigrated(at url: URL) throws -> ModelContainer {
        let schema = WevoApp.schema
        return try ModelContainer(
            for: schema,
            migrationPlan: SpaceMigrationPlan.self,
            configurations: [configuration(url: url, schema: schema)]
        )
    }

    private func migratedSpaces(at url: URL) throws -> [SpaceSwiftData] {
        let container = try openMigrated(at: url)
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<SpaceSwiftData>()
        descriptor.sortBy = [SortDescriptor(\.orderIndex)]
        return try context.fetch(descriptor)
    }

    // MARK: - Fixtures

    private func makeV1Space(
        id: UUID = UUID(),
        name: String = "V1 Space",
        urlString: String,
        orderIndex: Int = 0
    ) -> SchemaV1.SpaceSwiftData {
        SchemaV1.SpaceSwiftData(
            id: id,
            name: name,
            urlString: urlString,
            defaultIdentityID: nil,
            orderIndex: orderIndex,
            createdAt: .now,
            updatedAt: .now
        )
    }

    private func makeV2Space(
        id: UUID = UUID(),
        name: String = "V2 Space",
        urlString: String,
        nodeURLs: [String] = [],
        orderIndex: Int = 0
    ) -> SchemaV2.SpaceSwiftData {
        SchemaV2.SpaceSwiftData(
            id: id,
            name: name,
            urlString: urlString,
            nodeURLs: nodeURLs,
            defaultIdentityID: nil,
            orderIndex: orderIndex,
            createdAt: .now,
            updatedAt: .now
        )
    }

    // MARK: - V1 → V2 → V3

    /// A store written by the original release (urlString only) must come out the far end of the
    /// whole stage chain with its URL carried into nodeURLs.
    @Test func testV1StoreMigratesURLStringIntoNodeURLs() throws {
        try withTemporaryStore { url in
            let id = UUID()
            try seed(SchemaV1.self, at: url) { context in
                context.insert(makeV1Space(id: id, name: "Legacy", urlString: "https://v1.example.com"))
            }

            let spaces = try migratedSpaces(at: url)

            #expect(spaces.count == 1)
            #expect(spaces.first?.id == id)
            #expect(spaces.first?.name == "Legacy")
            #expect(spaces.first?.nodeURLs == ["https://v1.example.com"])
        }
    }

    // MARK: - V2 → V3

    /// The load-bearing custom stage on its own: urlString set, nodeURLs still empty.
    @Test func testV2StoreWithEmptyNodeURLsMigratesURLString() throws {
        try withTemporaryStore { url in
            let id = UUID()
            try seed(SchemaV2.self, at: url) { context in
                context.insert(makeV2Space(id: id, urlString: "https://v2.example.com", nodeURLs: []))
            }

            let spaces = try migratedSpaces(at: url)

            #expect(spaces.count == 1)
            #expect(spaces.first?.id == id)
            #expect(spaces.first?.nodeURLs == ["https://v2.example.com"])
        }
    }

    /// A record that already carries nodeURLs was written by the multi-node build and is the source
    /// of truth; the migration must not overwrite it with the stale single urlString.
    @Test func testExistingNodeURLsAreNotClobbered() throws {
        try withTemporaryStore { url in
            let existing = ["https://primary.example.com", "https://peer.example.com"]
            try seed(SchemaV2.self, at: url) { context in
                context.insert(
                    makeV2Space(urlString: "https://stale.example.com", nodeURLs: existing)
                )
            }

            let spaces = try migratedSpaces(at: url)

            #expect(spaces.count == 1)
            #expect(spaces.first?.nodeURLs == existing)
        }
    }

    /// The other half of the willMigrate guard: nothing to copy, so nodeURLs stays empty rather
    /// than gaining an empty-string entry.
    @Test func testEmptyURLStringLeavesNodeURLsEmpty() throws {
        try withTemporaryStore { url in
            try seed(SchemaV2.self, at: url) { context in
                context.insert(makeV2Space(name: "No URL", urlString: "", nodeURLs: []))
            }

            let spaces = try migratedSpaces(at: url)

            #expect(spaces.count == 1)
            #expect(spaces.first?.name == "No URL")
            #expect(spaces.first?.nodeURLs.isEmpty == true)
        }
    }

    /// What `migrationMapping`'s keying by `id.uuidString` is actually for: each record must get
    /// back its own URL. A single-record test passes even if every record got the same value.
    @Test func testMultipleRecordsMigrateIndependently() throws {
        try withTemporaryStore { url in
            let ids = (0..<3).map { _ in UUID() }
            try seed(SchemaV2.self, at: url) { context in
                for (index, id) in ids.enumerated() {
                    context.insert(
                        makeV2Space(
                            id: id,
                            name: "Space \(index)",
                            urlString: "https://node\(index).example.com",
                            nodeURLs: [],
                            orderIndex: index
                        )
                    )
                }
            }

            let spaces = try migratedSpaces(at: url)

            #expect(spaces.count == 3)
            for (index, space) in spaces.enumerated() {
                #expect(space.id == ids[index])
                #expect(space.name == "Space \(index)")
                #expect(space.nodeURLs == ["https://node\(index).example.com"])
            }
        }
    }

    /// Mixed store: the three guard outcomes coexisting in one migration, which also proves the
    /// mapping does not leak a URL onto a record that did not ask for one.
    @Test func testMixedRecordsEachFollowTheirOwnGuardOutcome() throws {
        try withTemporaryStore { url in
            try seed(SchemaV2.self, at: url) { context in
                context.insert(
                    makeV2Space(name: "Needs copy", urlString: "https://copy.example.com", orderIndex: 0)
                )
                context.insert(
                    makeV2Space(
                        name: "Already migrated",
                        urlString: "https://stale.example.com",
                        nodeURLs: ["https://kept.example.com"],
                        orderIndex: 1
                    )
                )
                context.insert(
                    makeV2Space(name: "Nothing to copy", urlString: "", orderIndex: 2)
                )
            }

            let spaces = try migratedSpaces(at: url)

            #expect(spaces.count == 3)
            #expect(spaces.first { $0.name == "Needs copy" }?.nodeURLs == ["https://copy.example.com"])
            #expect(spaces.first { $0.name == "Already migrated" }?.nodeURLs == ["https://kept.example.com"])
            #expect(spaces.first { $0.name == "Nothing to copy" }?.nodeURLs.isEmpty == true)
        }
    }

    // MARK: - Propose and Contact

    private let proposeID = UUID()
    private let spaceID = UUID()
    private let identityID = UUID()
    private let contactID = UUID()
    private let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
    private let updatedAt = Date(timeIntervalSince1970: 1_700_000_001)

    /// Each version has its own Propose and Contact class, so a field missing from one of them
    /// would be dropped on the way to the newest version.
    @Test func testV1ProposeAndContactKeepEveryField() throws {
        try withTemporaryStore { url in
            try seed(SchemaV1.self, at: url) { context in
                let propose = SchemaV1.ProposeSwiftData()
                propose.id = proposeID
                propose.spaceID = spaceID
                propose.createdAt = createdAt
                propose.updatedAt = updatedAt
                propose.signatureVersion = 7
                propose.message = "message"
                propose.payloadHash = "payloadHash"
                propose.creatorPublicKey = "creatorPublicKey"
                propose.creatorSignature = "creatorSignature"
                propose.counterpartyPublicKey = "counterpartyPublicKey"
                propose.counterpartySignSignature = "counterpartySignSignature"
                propose.counterpartySignTimestamp = "counterpartySignTimestamp"
                propose.counterpartyHonorSignature = "counterpartyHonorSignature"
                propose.counterpartyHonorTimestamp = "counterpartyHonorTimestamp"
                propose.counterpartyPartSignature = "counterpartyPartSignature"
                propose.counterpartyPartTimestamp = "counterpartyPartTimestamp"
                propose.creatorHonorSignature = "creatorHonorSignature"
                propose.creatorHonorTimestamp = "creatorHonorTimestamp"
                propose.creatorPartSignature = "creatorPartSignature"
                propose.creatorPartTimestamp = "creatorPartTimestamp"
                propose.creatorDissolveSignature = "creatorDissolveSignature"
                propose.creatorDissolveTimestamp = "creatorDissolveTimestamp"
                propose.counterpartyDissolveSignature = "counterpartyDissolveSignature"
                propose.counterpartyDissolveTimestamp = "counterpartyDissolveTimestamp"
                context.insert(propose)

                let contact = SchemaV1.ContactSwiftData()
                contact.id = contactID
                contact.nickname = "nickname"
                contact.publicKey = "publicKey"
                contact.createdAt = createdAt
                context.insert(contact)
            }

            try expectMigratedProposeAndContact(at: url)
        }
    }

    @Test func testV2ProposeAndContactKeepEveryField() throws {
        try withTemporaryStore { url in
            try seed(SchemaV2.self, at: url) { context in
                let propose = SchemaV2.ProposeSwiftData()
                propose.id = proposeID
                propose.spaceID = spaceID
                propose.createdAt = createdAt
                propose.updatedAt = updatedAt
                propose.signatureVersion = 7
                propose.message = "message"
                propose.payloadHash = "payloadHash"
                propose.creatorPublicKey = "creatorPublicKey"
                propose.creatorSignature = "creatorSignature"
                propose.counterpartyPublicKey = "counterpartyPublicKey"
                propose.counterpartySignSignature = "counterpartySignSignature"
                propose.counterpartySignTimestamp = "counterpartySignTimestamp"
                propose.counterpartyHonorSignature = "counterpartyHonorSignature"
                propose.counterpartyHonorTimestamp = "counterpartyHonorTimestamp"
                propose.counterpartyPartSignature = "counterpartyPartSignature"
                propose.counterpartyPartTimestamp = "counterpartyPartTimestamp"
                propose.creatorHonorSignature = "creatorHonorSignature"
                propose.creatorHonorTimestamp = "creatorHonorTimestamp"
                propose.creatorPartSignature = "creatorPartSignature"
                propose.creatorPartTimestamp = "creatorPartTimestamp"
                propose.creatorDissolveSignature = "creatorDissolveSignature"
                propose.creatorDissolveTimestamp = "creatorDissolveTimestamp"
                propose.counterpartyDissolveSignature = "counterpartyDissolveSignature"
                propose.counterpartyDissolveTimestamp = "counterpartyDissolveTimestamp"
                context.insert(propose)

                let contact = SchemaV2.ContactSwiftData()
                contact.id = contactID
                contact.nickname = "nickname"
                contact.publicKey = "publicKey"
                contact.createdAt = createdAt
                context.insert(contact)
            }

            try expectMigratedProposeAndContact(at: url)
        }
    }

    /// Separate from the test, so that the store is closed when it is opened again.
    private func writeReleasedV3Store(at url: URL) throws {
        // Releases listed the models without a version, so the store records 1.0.0.
        let schema = Schema([
            SchemaV3.SpaceSwiftData.self, SchemaV3.ProposeSwiftData.self, SchemaV3.ContactSwiftData.self
        ])
        let container = try ModelContainer(
            for: schema, configurations: [configuration(url: url, schema: schema)]
        )
        let context = ModelContext(container)
        context.insert(SchemaV3.SpaceSwiftData(
            id: spaceID, name: "Home", nodeURLs: ["https://a.example.com", "https://b.example.com"],
            defaultIdentityID: identityID, orderIndex: 3, createdAt: createdAt, updatedAt: updatedAt
        ))
        context.insert(SchemaV3.SpaceSwiftData(
            id: UUID(), name: "Local", nodeURLs: [],
            defaultIdentityID: nil, orderIndex: 4, createdAt: createdAt, updatedAt: updatedAt
        ))
        context.insert(SchemaV3.ProposeSwiftData(
            id: proposeID, message: "message", payloadHash: "payloadHash", spaceID: spaceID,
            creatorPublicKey: "creatorPublicKey", creatorSignature: "creatorSignature",
            counterpartyPublicKey: "counterpartyPublicKey",
            counterpartySignSignature: "counterpartySignSignature",
            counterpartySignTimestamp: "counterpartySignTimestamp",
            counterpartyHonorSignature: "counterpartyHonorSignature",
            counterpartyHonorTimestamp: "counterpartyHonorTimestamp",
            counterpartyPartSignature: "counterpartyPartSignature",
            counterpartyPartTimestamp: "counterpartyPartTimestamp",
            creatorHonorSignature: "creatorHonorSignature",
            creatorHonorTimestamp: "creatorHonorTimestamp",
            creatorPartSignature: "creatorPartSignature",
            creatorPartTimestamp: "creatorPartTimestamp",
            creatorDissolveSignature: "creatorDissolveSignature",
            creatorDissolveTimestamp: "creatorDissolveTimestamp",
            counterpartyDissolveSignature: "counterpartyDissolveSignature",
            counterpartyDissolveTimestamp: "counterpartyDissolveTimestamp",
            signatureVersion: 7, createdAt: createdAt, updatedAt: updatedAt
        ))
        context.insert(SchemaV3.ContactSwiftData(
            id: contactID, nickname: "nickname", publicKey: "publicKey", createdAt: createdAt
        ))
        try context.save()
    }

    /// The store that every App Store release so far has written. If it does not open, the app cannot
    /// launch, so this one is made exactly as those releases made it and opened as the app opens it.
    @Test func testReleasedV3StoreOpensWithTheSameContents() throws {
        try withTemporaryStore { url in
            try writeReleasedV3Store(at: url)

            // Twice: the first open migrates the store, and the second finds it migrated.
            for _ in 1...2 {
                try expectMigratedProposeAndContact(at: url)

                let context = ModelContext(try openMigrated(at: url))
                let spaces = try context.fetch(FetchDescriptor<SpaceSwiftData>(sortBy: [SortDescriptor(\.orderIndex)]))
                #expect(spaces.map(\.name) == ["Home", "Local"])
                #expect(spaces.map(\.nodeURLs) == [["https://a.example.com", "https://b.example.com"], []])
                #expect(spaces.map(\.defaultIdentityID) == [identityID, nil])
                #expect(spaces.map(\.orderIndex) == [3, 4])
                #expect(spaces.map(\.createdAt) == [createdAt, createdAt])
                #expect(spaces.map(\.updatedAt) == [updatedAt, updatedAt])
                #expect(spaces.first?.id == spaceID)

                #expect(try context.fetchCount(FetchDescriptor<TaggedPropose>()) == 0)
                #expect(try context.fetchCount(FetchDescriptor<TaggedContact>()) == 0)
            }

            // The new tables can be written to, and the old records stay beside them.
            let context = ModelContext(try openMigrated(at: url))
            context.insert(TaggedContact(
                id: UUID(), suiteID: "future-v1", nickname: "Bob", publicKey: "future key", createdAt: createdAt
            ))
            try context.save()
            #expect(try context.fetchCount(FetchDescriptor<TaggedContact>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<ContactSwiftData>()) == 1)
        }
    }

    /// String fields are seeded with their own name, so a swapped pair fails too.
    private func expectMigratedProposeAndContact(at url: URL) throws {
        let context = ModelContext(try openMigrated(at: url))

        let proposes = try context.fetch(FetchDescriptor<ProposeSwiftData>())
        #expect(proposes.count == 1)
        let propose = try #require(proposes.first)
        #expect(propose.id == proposeID)
        #expect(propose.spaceID == spaceID)
        #expect(propose.createdAt == createdAt)
        #expect(propose.updatedAt == updatedAt)
        #expect(propose.signatureVersion == 7)
        #expect(propose.message == "message")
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

        let contacts = try context.fetch(FetchDescriptor<ContactSwiftData>())
        #expect(contacts.count == 1)
        let contact = try #require(contacts.first)
        #expect(contact.id == contactID)
        #expect(contact.nickname == "nickname")
        #expect(contact.publicKey == "publicKey")
        #expect(contact.createdAt == createdAt)
    }
}
