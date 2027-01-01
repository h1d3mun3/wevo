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

    /// The P-256 one if the ID names both kinds. Use `fetchLatest` for a propose that is already known.
    func fetch(by id: UUID) throws -> Propose {
        do {
            return try p256.fetch(by: id)
        } catch ProposeRepositoryError.proposeNotFound {
            return try tagged.fetch(by: id)
        }
    }

    func fetchLatest(of propose: Propose) throws -> Propose {
        try repository(of: propose).fetchLatest(of: propose)
    }

    func fetchExisting(for received: Propose) throws -> Propose {
        switch try received.signedMessageLayout {
        case .v1: try p256.fetch(by: received.id)
        case .v2: try tagged.fetch(by: received.id)
        }
    }

    func update(_ propose: Propose) throws {
        try repository(of: propose).update(propose)
    }

    func delete(_ propose: Propose) throws {
        try repository(of: propose).delete(propose)
    }

    func deleteAll(for spaceID: UUID) throws {
        try p256.deleteAll(for: spaceID)
        try tagged.deleteAll(for: spaceID)
    }

    // MARK: - Private

    /// By where it is stored, not by its ID alone: sync can bring together one ID that two devices
    /// used for different kinds.
    private func repository(of propose: Propose) -> ProposeRepository {
        propose.isTagged ? tagged : p256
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
