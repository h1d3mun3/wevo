//
//  FailedSaveTests.swift
//  WevoTests
//

import Foundation
import SwiftData
import Testing
@testable import Wevo

/// A change that could not be saved must be gone. All repositories share one context, so the next
/// successful save, by any of them or by autosave, would write it after the user was told it failed.
struct FailedSaveTests {
    nonisolated private static let mldsaKeys = SignedMessageV2Vectors.shared.keys.map(\.publicKey)

    private let createdAt = Date(timeIntervalSince1970: 1_700_000_000)

    /// Runs `body` on a store that holds what `seed` inserts and then refuses every save.
    private func withStoreThatCannotSave(
        seed: (ModelContext) throws -> Void, _ body: (ModelContext) throws -> Void
    ) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        func container(allowsSave: Bool) throws -> ModelContainer {
            // Mirroring must stay off: see `ProposeRepositoryTests`.
            try ModelContainer(for: WevoApp.schema, configurations: ModelConfiguration(
                schema: WevoApp.schema, url: directory.appendingPathComponent("test.store"),
                allowsSave: allowsSave, cloudKitDatabase: .none
            ))
        }
        let writable = try container(allowsSave: true)
        try withExtendedLifetime(writable) { try seed(writable.mainContext) }
        let readOnly = try container(allowsSave: false)
        try withExtendedLifetime(readOnly) { try body(readOnly.mainContext) }
    }

    // MARK: - Propose

    private func proposeRepository(signatureVersion: Int, _ context: ModelContext) -> any ProposeRepository {
        signatureVersion == 1 ? ProposeRepositoryImpl(modelContext: context) : TaggedProposeRepository(modelContext: context)
    }

    private func propose(signatureVersion: Int, spaceID: UUID = UUID()) -> Propose {
        let keys = signatureVersion == 1 ? [testKey("alice"), testKey("bob")] : Self.mldsaKeys
        return Propose(
            id: UUID(), spaceID: spaceID, message: "message",
            creatorPublicKey: keys[0], creatorSignature: "creatorSignature", counterpartyPublicKey: keys[1],
            signatureVersion: signatureVersion, createdAt: createdAt, updatedAt: createdAt
        )
    }

    @Test(arguments: [1, 2])
    func testProposeChangesThatCannotBeSavedAreUndone(signatureVersion: Int) throws {
        let stored = propose(signatureVersion: signatureVersion)
        let sibling = propose(signatureVersion: signatureVersion, spaceID: stored.spaceID)

        try withStoreThatCannotSave { context in
            let repository = proposeRepository(signatureVersion: signatureVersion, context)
            try repository.create(stored, spaceID: stored.spaceID)
            try repository.create(sibling, spaceID: sibling.spaceID)
        } _: { context in
            let repository = proposeRepository(signatureVersion: signatureVersion, context)
            @MainActor func expectNothingChanged(after change: String) throws {
                #expect(!context.hasChanges, "\(change)")
                #expect(Set(try repository.fetchAll().map(\.id)) == [stored.id, sibling.id], "\(change)")
                let propose = try repository.fetch(by: stored.id)
                #expect(propose.counterpartySignSignature == nil, "\(change)")
                #expect(propose.counterpartySignTimestamp == nil, "\(change)")
                #expect(propose.updatedAt == createdAt, "\(change)")
            }

            let new = propose(signatureVersion: signatureVersion)
            var error = #expect(throws: ProposeRepositoryError.self) { try repository.create(new, spaceID: new.spaceID) }
            guard case .saveError = error else { Issue.record("create: \(String(describing: error))"); return }
            try expectNothingChanged(after: "create")

            var signed = stored
            signed.counterpartySignSignature = "signature"
            signed.counterpartySignTimestamp = "timestamp"
            signed.updatedAt = .now
            error = #expect(throws: ProposeRepositoryError.self) { try repository.update(signed) }
            guard case .saveError = error else { Issue.record("update: \(String(describing: error))"); return }
            try expectNothingChanged(after: "update")

            error = #expect(throws: ProposeRepositoryError.self) { try repository.delete(stored) }
            guard case .deleteError = error else { Issue.record("delete: \(String(describing: error))"); return }
            try expectNothingChanged(after: "delete")

            error = #expect(throws: ProposeRepositoryError.self) { try repository.deleteAll(for: stored.spaceID) }
            guard case .deleteError = error else { Issue.record("deleteAll: \(String(describing: error))"); return }
            try expectNothingChanged(after: "deleteAll")
        }
    }

    // MARK: - Contact

    @Test(arguments: [false, true])
    func testContactChangesThatCannotBeSavedAreUndone(isTagged: Bool) throws {
        func repository(_ context: ModelContext) -> any ContactRepository {
            isTagged ? TaggedContactRepository(modelContext: context) : ContactRepositoryImpl(modelContext: context)
        }
        let keys = isTagged ? Self.mldsaKeys : [testKey("alice"), testKey("bob")]
        let stored = Contact(id: UUID(), nickname: "Alice", publicKey: keys[0], createdAt: createdAt)

        try withStoreThatCannotSave { context in
            try repository(context).create(stored)
        } _: { context in
            let repository = repository(context)
            @MainActor func expectNothingChanged(after change: String) throws {
                #expect(!context.hasChanges, "\(change)")
                let contacts = try repository.fetchAll()
                #expect(contacts.map(\.id) == [stored.id], "\(change)")
                #expect(contacts.map(\.nickname) == ["Alice"], "\(change)")
                #expect(contacts.map(\.publicKey) == [keys[0]], "\(change)")
            }

            var error = #expect(throws: ContactRepositoryError.self) {
                try repository.create(Contact(id: UUID(), nickname: "Bob", publicKey: keys[1], createdAt: createdAt))
            }
            guard case .saveError = error else { Issue.record("create: \(String(describing: error))"); return }
            try expectNothingChanged(after: "create")

            error = #expect(throws: ContactRepositoryError.self) {
                try repository.update(Contact(id: stored.id, nickname: "Bob", publicKey: keys[1], createdAt: createdAt))
            }
            guard case .saveError = error else { Issue.record("update: \(String(describing: error))"); return }
            try expectNothingChanged(after: "update")

            error = #expect(throws: ContactRepositoryError.self) { try repository.delete(stored) }
            guard case .deleteError = error else { Issue.record("delete: \(String(describing: error))"); return }
            try expectNothingChanged(after: "delete")
        }
    }

    // MARK: - Space

    private func space(id: UUID = UUID(), name: String) -> Space {
        Space(
            id: id, name: name, url: "https://\(name).example", defaultIdentityID: nil,
            orderIndex: 0, createdAt: createdAt, updatedAt: createdAt
        )
    }

    @Test func testSpaceChangesThatCannotBeSavedAreUndone() throws {
        let stored = space(name: "old")

        try withStoreThatCannotSave { context in
            try SpaceRepositoryImpl(modelContext: context).create(stored)
        } _: { context in
            let repository = SpaceRepositoryImpl(modelContext: context)
            @MainActor func expectNothingChanged(after change: String) throws {
                #expect(!context.hasChanges, "\(change)")
                let spaces = try repository.fetchAll()
                #expect(spaces.map(\.id) == [stored.id], "\(change)")
                #expect(spaces.map(\.name) == ["old"], "\(change)")
                #expect(spaces.map(\.url) == [stored.url], "\(change)")
            }

            var error = #expect(throws: SpaceRepositoryError.self) { try repository.create(space(name: "new")) }
            guard case .saveError = error else { Issue.record("create: \(String(describing: error))"); return }
            try expectNothingChanged(after: "create")

            error = #expect(throws: SpaceRepositoryError.self) { try repository.update(space(id: stored.id, name: "new")) }
            guard case .saveError = error else { Issue.record("update: \(String(describing: error))"); return }
            try expectNothingChanged(after: "update")

            error = #expect(throws: SpaceRepositoryError.self) { try repository.delete(by: stored.id) }
            guard case .deleteError = error else { Issue.record("delete: \(String(describing: error))"); return }
            try expectNothingChanged(after: "delete")

            error = #expect(throws: SpaceRepositoryError.self) { try repository.deleteAll() }
            guard case .deleteError = error else { Issue.record("deleteAll: \(String(describing: error))"); return }
            try expectNothingChanged(after: "deleteAll")
        }
    }
}
