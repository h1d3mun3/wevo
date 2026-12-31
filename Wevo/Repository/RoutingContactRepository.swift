//
//  RoutingContactRepository.swift
//  Wevo
//

import Foundation

/// Shows the contacts with a P-256 key and those of every other suite as one collection.
///
/// They are stored apart, so that older versions of the app, which share the store through iCloud,
/// cannot see or overwrite what they do not understand (Decision 0009).
@MainActor
final class RoutingContactRepository: ContactRepository {
    private let p256: ContactRepository
    private let tagged: ContactRepository

    init(p256: ContactRepository, tagged: ContactRepository) {
        self.p256 = p256
        self.tagged = tagged
    }

    func create(_ contact: Contact) throws {
        if PublicKeyMaterial.isP256Key(contact.publicKey) {
            try p256.create(contact)
        } else {
            // Refuses a key that this version cannot use.
            try tagged.create(contact)
        }
    }

    /// Oldest first, like each of the two lists.
    func fetchAll() throws -> [Contact] {
        (try p256.fetchAll() + tagged.fetchAll()).sorted { $0.createdAt < $1.createdAt }
    }

    func fetch(by id: UUID) throws -> Contact {
        try whereStored { try $0.fetch(by: id) }
    }

    func update(_ contact: Contact) throws {
        let stored: Contact
        do {
            stored = try p256.fetch(by: contact.id)
        } catch ContactRepositoryError.contactNotFound {
            return try tagged.update(contact)
        }
        // An existing key may be anything (#170), but a new one must be what older versions expect.
        guard contact.publicKey == stored.publicKey || PublicKeyMaterial.isP256Key(contact.publicKey) else {
            throw ContactPublicKeyError.unusable
        }
        try p256.update(contact)
    }

    /// By where it is stored, not by its ID alone: sync can bring together one ID that two devices
    /// used for different kinds.
    func delete(_ contact: Contact) throws {
        try (contact.isTagged ? tagged : p256).delete(contact)
    }

    private func whereStored<T>(_ operation: (ContactRepository) throws -> T) throws -> T {
        do {
            return try operation(p256)
        } catch ContactRepositoryError.contactNotFound {
            return try operation(tagged)
        }
    }
}
