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

    /// The P-256 one if the ID names both kinds. Use `fetchLatest` for a contact that is already known.
    func fetch(by id: UUID) throws -> Contact {
        do {
            return try p256.fetch(by: id)
        } catch ContactRepositoryError.contactNotFound {
            return try tagged.fetch(by: id)
        }
    }

    func fetchLatest(of contact: Contact) throws -> Contact {
        try repository(of: contact).fetchLatest(of: contact)
    }

    func update(_ contact: Contact) throws {
        guard !contact.isTagged else { return try tagged.update(contact) }
        let stored = try p256.fetch(by: contact.id)
        // An existing key may be anything (#170), but a new one must be what older versions expect.
        guard contact.publicKey == stored.publicKey || PublicKeyMaterial.isP256Key(contact.publicKey) else {
            throw ContactPublicKeyError.unusable
        }
        try p256.update(contact)
    }

    func delete(_ contact: Contact) throws {
        try repository(of: contact).delete(contact)
    }

    /// By where it is stored, not by its ID alone: sync can bring together one ID that two devices
    /// used for different kinds.
    private func repository(of contact: Contact) -> ContactRepository {
        contact.isTagged ? tagged : p256
    }
}
