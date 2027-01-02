//
//  TaggedProposeRepository.swift
//  Wevo
//

import Foundation
import SwiftData

/// Proposes whose participants use a suite other than P-256 (Decision 0009). A propose that this
/// version cannot verify is read-only: `update` refuses it.
final class TaggedProposeRepository: ProposeRepository {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func create(_ propose: Propose, spaceID: UUID) throws {
        guard try propose.signedMessageLayout == .v2,
              let creatorSuiteID = PublicKeyMaterial(propose.creatorPublicKey)?.suiteID,
              // One tag for the record, so every participant's key has to be of that suite.
              let suiteID = SignatureSuiteID(tag: creatorSuiteID.rawValue, publicKeys: propose.allParticipantPublicKeys)
        else {
            throw SignedMessageLayout.Unsupported.notAvailable
        }
        modelContext.insert(TaggedRecordConverter.toModel(from: propose, suiteID: suiteID, spaceID: spaceID))
        try save(orThrow: ProposeRepositoryError.saveError)
    }

    func fetchAll() throws -> [Propose] {
        try models().map(TaggedRecordConverter.toEntity)
    }

    func fetchAll(for spaceID: UUID) throws -> [Propose] {
        try models(#Predicate { $0.spaceID == spaceID }).map(TaggedRecordConverter.toEntity)
    }

    func fetchAllOrphaned(validSpaceIDs: Set<UUID>) throws -> [Propose] {
        try models().filter { !validSpaceIDs.contains($0.spaceID) }.map(TaggedRecordConverter.toEntity)
    }

    func fetch(by id: UUID) throws -> Propose {
        TaggedRecordConverter.toEntity(from: try model(id: id))
    }

    func update(_ propose: Propose) throws {
        let model = try model(id: propose.id)
        guard !TaggedRecordConverter.toEntity(from: model).isReadOnly else { throw ReadOnlyRecordError.cannotVerify }
        TaggedRecordConverter.updateModel(model, with: propose)
        try save(orThrow: ProposeRepositoryError.saveError)
    }

    func delete(_ propose: Propose) throws {
        modelContext.delete(try model(id: propose.id))
        try save(orThrow: ProposeRepositoryError.deleteError)
    }

    func deleteAll(for spaceID: UUID) throws {
        for model in try models(#Predicate { $0.spaceID == spaceID }) {
            modelContext.delete(model)
        }
        try save(orThrow: ProposeRepositoryError.deleteError)
    }

    // MARK: - Private

    /// Newest first.
    private func models(_ predicate: Predicate<TaggedPropose>? = nil) throws -> [TaggedPropose] {
        do {
            return try modelContext.fetch(
                FetchDescriptor(predicate: predicate, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
            )
        } catch {
            throw ProposeRepositoryError.fetchError(error)
        }
    }

    private func model(id: UUID) throws -> TaggedPropose {
        guard let model = try models(#Predicate { $0.id == id }).first else {
            throw ProposeRepositoryError.proposeNotFound(id)
        }
        return model
    }

    private func save(orThrow wrap: (Error) -> ProposeRepositoryError) throws {
        do {
            try modelContext.saveOrRollBack()
        } catch {
            throw wrap(error)
        }
    }
}
