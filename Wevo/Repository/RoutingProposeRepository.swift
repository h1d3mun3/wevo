//
//  RoutingProposeRepository.swift
//  Wevo
//

import Foundation

/// Shows the P-256 proposes and those of every other suite as one collection.
///
/// They are stored apart, so that older versions of the app, which share the store through iCloud,
/// cannot see or overwrite what they do not understand (Decision 0009).
final class RoutingProposeRepository: ProposeRepository {
    private let p256: ProposeRepository
    private let tagged: ProposeRepository

    init(p256: ProposeRepository, tagged: ProposeRepository) {
        self.p256 = p256
        self.tagged = tagged
    }

    func create(_ propose: Propose, spaceID: UUID) throws {
        switch try propose.signedMessageLayout {
        case .v1:
            try requireMissing(propose.id, in: tagged)
            try p256.create(propose, spaceID: spaceID)
        case .v2:
            try requireMissing(propose.id, in: p256)
            try tagged.create(propose, spaceID: spaceID)
        }
    }

    func fetchAll() throws -> [Propose] {
        merged(try p256.fetchAll(), try tagged.fetchAll())
    }

    func fetchAll(for spaceID: UUID) throws -> [Propose] {
        merged(try p256.fetchAll(for: spaceID), try tagged.fetchAll(for: spaceID))
    }

    func fetchAllOrphaned(validSpaceIDs: Set<UUID>) throws -> [Propose] {
        merged(try p256.fetchAllOrphaned(validSpaceIDs: validSpaceIDs), try tagged.fetchAllOrphaned(validSpaceIDs: validSpaceIDs))
    }

    func fetch(by id: UUID) throws -> Propose {
        try whereStored { try $0.fetch(by: id) }
    }

    func update(_ propose: Propose) throws {
        // A P-256 one with the same ID must not be overwritten.
        if (try? propose.signedMessageLayout) == .v2 { return try tagged.update(propose) }
        try whereStored { try $0.update(propose) }
    }

    /// By where it is stored, not by its ID alone: sync can bring together one ID that two devices
    /// used for different kinds.
    func delete(_ propose: Propose) throws {
        try (propose.isTagged ? tagged : p256).delete(propose)
    }

    func deleteAll(for spaceID: UUID) throws {
        try p256.deleteAll(for: spaceID)
        try tagged.deleteAll(for: spaceID)
    }

    // MARK: - Private

    private func whereStored<T>(_ operation: (ProposeRepository) throws -> T) throws -> T {
        do {
            return try operation(p256)
        } catch ProposeRepositoryError.proposeNotFound {
            return try operation(tagged)
        }
    }

    /// One ID must not name a propose in both places: only one of them could be found by it.
    private func requireMissing(_ id: UUID, in repository: ProposeRepository) throws {
        do {
            _ = try repository.fetch(by: id)
        } catch ProposeRepositoryError.proposeNotFound {
            return
        }
        throw ProposeRepositoryError.alreadyExists(id)
    }

    /// Newest first, like each of the two lists.
    private func merged(_ p256: [Propose], _ tagged: [Propose]) -> [Propose] {
        (p256 + tagged).sorted { $0.createdAt > $1.createdAt }
    }
}
