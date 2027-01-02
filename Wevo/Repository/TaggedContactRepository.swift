//
//  TaggedContactRepository.swift
//  Wevo
//

import Foundation
import SwiftData

/// Contacts whose key belongs to a suite other than P-256 (Decision 0009). A contact whose key this
/// version cannot use is read-only: `update` refuses it.
@MainActor
final class TaggedContactRepository: ContactRepository {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func create(_ contact: Contact) throws {
        guard let suiteID = PublicKeyMaterial(contact.publicKey)?.suiteID, suiteID != .p256V1 else {
            throw ContactPublicKeyError.unusable
        }
        modelContext.insert(TaggedRecordConverter.toModel(from: contact, suiteID: suiteID))
        try save(orThrow: ContactRepositoryError.saveError)
    }

    func fetchAll() throws -> [Contact] {
        try models().map(TaggedRecordConverter.toEntity)
    }

    func fetch(by id: UUID) throws -> Contact {
        TaggedRecordConverter.toEntity(from: try model(id: id))
    }

    func update(_ contact: Contact) throws {
        let model = try model(id: contact.id)
        guard !TaggedRecordConverter.toEntity(from: model).isReadOnly else { throw ReadOnlyRecordError.cannotVerify }
        // A key of another suite would no longer match the tag.
        guard SignatureSuiteID(tag: model.suiteID, publicKeys: [contact.publicKey]) != nil else {
            throw ContactPublicKeyError.unusable
        }
        model.nickname = contact.nickname
        model.publicKey = contact.publicKey
        try save(orThrow: ContactRepositoryError.saveError)
    }

    func delete(_ contact: Contact) throws {
        modelContext.delete(try model(id: contact.id))
        try save(orThrow: ContactRepositoryError.deleteError)
    }

    // MARK: - Private

    /// Oldest first.
    private func models(_ predicate: Predicate<TaggedContact>? = nil) throws -> [TaggedContact] {
        do {
            return try modelContext.fetch(
                FetchDescriptor(predicate: predicate, sortBy: [SortDescriptor(\.createdAt, order: .forward)])
            )
        } catch {
            throw ContactRepositoryError.fetchError(error)
        }
    }

    private func model(id: UUID) throws -> TaggedContact {
        guard let model = try models(#Predicate { $0.id == id }).first else {
            throw ContactRepositoryError.contactNotFound(id)
        }
        return model
    }

    private func save(orThrow wrap: (Error) -> ContactRepositoryError) throws {
        do {
            try modelContext.saveOrRollBack()
        } catch {
            throw wrap(error)
        }
    }
}
