//
//  KeychainRepository.swift
//  Wevo
//
//  Created by hidemune on 3/5/26.
//

import Foundation
import Security
import os

/// Information for the IdentityKey stored in the Keychain
private struct IdentityKeyChainItem {
    let id: UUID
    let nickname: String
    let privateKey: PrivateKeyMaterial
    let publicKey: String // JWK string
}

/// Metadata only
private struct IdentityMetadataKeychainItem: Codable {
    let id: UUID
    let nickname: String
    let publicKey: String // JWK string
}

/// The metadata of an identity in a suite other than P-256.
private struct TaggedMetadata: Codable {
    let id: UUID
    let nickname: String
    let publicKey: String
    let suite: String

    var isUsable: Bool {
        SignatureSuiteID(tag: suite, publicKeys: [publicKey]) != nil
    }
}

/// The private key of an identity in a suite other than P-256.
private struct TaggedPrivateKey: Codable {
    let suite: String
    let privateKey: Data
}

enum KeychainError: Error, Equatable {
    case duplicateItem
    case itemNotFound
    case invalidData
    case unhandledError(status: OSStatus)
    case biometricAuthFailed
    case accessControlCreationFailed
    /// A replacement failed, and what it had changed could not be put back.
    case restoreFailed
    /// The private key under this ID is not the expected one.
    case anotherPrivateKey
}

/// A signature that was just made does not belong to the identity it was made for.
struct OwnSignatureInvalidError: LocalizedError {
    var errorDescription: String? {
        "The private key on this device does not belong to this identity, so nothing was signed."
    }
}

protocol KeychainRepository {
    /// Stores `publicKey` as it is spelled. Throws if it does not belong to `privateKey`.
    func createIdentity(id: UUID, nickname: String, publicKey: String, privateKey: PrivateKeyMaterial) throws
    func getAllIdentities() throws -> [Identity]
    /// The identities with this ID, at most one in each store: sync can bring the two together.
    func getIdentities(id: UUID) throws -> (p256: Identity?, tagged: Identity?)
    func getPrivateKey(id: UUID, isTagged: Bool) throws -> PrivateKeyMaterial
    /// Whether a private key is stored under this ID, with or without metadata.
    func hasPrivateKey(id: UUID, isTagged: Bool) throws -> Bool
    /// Overwrites the P-256 identity under this ID. If this throws, the previous one is still there,
    /// unless the error is `restoreFailed`. The public key is as for `createIdentity`.
    func replaceIdentity(id: UUID, nickname: String, publicKey: String, privateKey: PrivateKeyMaterial) throws
    func updateNickname(id: UUID, isTagged: Bool, newNickname: String) throws
    /// For a private key of a suite other than P-256 that is stored without its metadata, for example
    /// because that did not sync. Throws `anotherPrivateKey` if the stored one is not `privateKey`.
    func addMissingTaggedMetadata(id: UUID, nickname: String, privateKey: PrivateKeyMaterial) throws
    func deleteIdentityKey(id: UUID, isTagged: Bool) throws
    func deleteAllIdentityKeys() throws
    func migrateKey(id: UUID) throws
    /// Throws `OwnSignatureInvalidError` if the public key of `identity` cannot verify the signature.
    func signMessage(_ message: Data, as identity: Identity) throws -> String
    func verifySignature(_ signature: String, for message: Data, withPublicKeyString publicKeyString: String) throws -> Bool
}

extension KeychainRepository {
    /// For a new key, whose public key has no spelling yet.
    func createIdentity(id: UUID, nickname: String, privateKey: PrivateKeyMaterial) throws {
        try createIdentity(id: id, nickname: nickname, publicKey: privateKey.publicKey, privateKey: privateKey)
    }

    /// Anything that cannot be checked counts as invalid.
    func isValidSignature(_ signature: String, for message: Data, publicKey: String) -> Bool {
        (try? verifySignature(signature, for: message, withPublicKeyString: publicKey)) == true
    }
}

/// The `kSecAttrService` names that identities are stored under. Permanent.
struct KeychainServices {
    let p256Metadata: String
    /// Holds P-256 keys only, without a tag: older versions of the app read every item here as one
    /// (Decision 0008).
    let p256PrivateKey: String
    /// The identities of every other suite. Each item names its suite (Decision 0009).
    let taggedMetadata: String
    let taggedPrivateKey: String

    /// Only tests pass a prefix, which moves every service at once.
    init(prefix: String = "com.wevo.identitykeys") {
        p256Metadata = "\(prefix).metadata"
        p256PrivateKey = "\(prefix).privatekey"
        taggedMetadata = "\(prefix).tagged.metadata"
        taggedPrivateKey = "\(prefix).tagged.privatekey"
    }
}

/// The Keychain calls that write. Only tests replace them, to make a write fail.
struct KeychainWrites {
    var add: (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) }
    var update: (CFDictionary, CFDictionary) -> OSStatus = { SecItemUpdate($0, $1) }
    var delete: (CFDictionary) -> OSStatus = { SecItemDelete($0) }
}

final class KeychainRepositoryImpl: KeychainRepository {
    /// Used for the P-256 items only.
    private let writes: KeychainWrites
    private let p256MetadataService: String
    private let p256PrivateKeyService: String
    private let taggedMetadataItems: KeychainItems
    private let taggedPrivateKeyItems: KeychainItems

    init(services: KeychainServices = KeychainServices(), writes: KeychainWrites = KeychainWrites()) {
        self.writes = writes
        p256MetadataService = services.p256Metadata
        p256PrivateKeyService = services.p256PrivateKey
        taggedMetadataItems = KeychainItems(service: services.taggedMetadata)
        taggedPrivateKeyItems = KeychainItems(service: services.taggedPrivateKey)
    }
    
    // MARK: - Save
    
    /// Create and save a new Identity
    func createIdentity(id: UUID, nickname: String, publicKey: String, privateKey: PrivateKeyMaterial) throws {
        try requirePublicKey(publicKey, of: privateKey)

        guard privateKey.suiteID == .p256V1 else {
            try createTaggedIdentity(
                id: id, nickname: nickname, publicKey: publicKey,
                suite: privateKey.suiteID.rawValue, privateKey: privateKey.bytes
            )
            return
        }
        try requireNoTaggedItem(id: id)
        // A key without metadata is possible. Write nothing beside it.
        try requireNoItem(in: KeychainItems(service: p256PrivateKeyService), id: id)

        let item = IdentityKeyChainItem(
            id: id,
            nickname: nickname,
            privateKey: privateKey,
            publicKey: publicKey
        )
        // First, so that a refused key leaves no metadata behind.
        let privateKeyBytes = try item.privateKey.untaggedP256Bytes
        try saveIdentityMetadata(item)
        do {
            try savePrivateKey(privateKeyBytes, id: id)
        } catch {
            removeAddedMetadata(id: id)
            throw error
        }
    }

    private func requirePublicKey(_ publicKey: String, of privateKey: PrivateKeyMaterial) throws {
        guard PublicKeyMaterial(try privateKey.publicKey) == PublicKeyMaterial(publicKey) else {
            throw KeychainError.invalidData
        }
    }

    /// Takes back the metadata that a failed `createIdentity` added, and no other item.
    private func removeAddedMetadata(id: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: p256MetadataService,
            kSecAttrAccount as String: id.uuidString,
            kSecAttrSynchronizable as String: true
        ]
        _ = writes.delete(query as CFDictionary)
    }

    /// Create an Identity in a suite other than P-256. Not private, so that tests can store a suite
    /// that this version does not know.
    func createTaggedIdentity(id: UUID, nickname: String, publicKey: String, suite: String, privateKey: Data) throws {
        try requireNoItem(in: KeychainItems(service: p256MetadataService), id: id)
        try requireNoItem(in: KeychainItems(service: p256PrivateKeyService), id: id)
        // Metadata can sync before its key. A key added and then rolled back here could sync and
        // remove that one on the other devices, so write nothing.
        try requireNoItem(in: taggedMetadataItems, id: id)

        let encoder = JSONEncoder()
        let metadata = try encoder.encode(TaggedMetadata(id: id, nickname: nickname, publicKey: publicKey, suite: suite))
        // The key first, so that an identity never shows up without one.
        try taggedPrivateKeyItems.add(try encoder.encode(TaggedPrivateKey(suite: suite, privateKey: privateKey)), id: id)
        do {
            try taggedMetadataItems.add(metadata, id: id)
        } catch {
            try? deleteItems(in: [taggedPrivateKeyItems.service], id: id)
            throw error
        }
    }

    func addMissingTaggedMetadata(id: UUID, nickname: String, privateKey: PrivateKeyMaterial) throws {
        let metadata = TaggedMetadata(
            id: id, nickname: nickname, publicKey: try privateKey.publicKey, suite: privateKey.suiteID.rawValue
        )
        try requireNoItem(in: KeychainItems(service: p256MetadataService), id: id)
        try requireNoItem(in: KeychainItems(service: p256PrivateKeyService), id: id)
        let data = try taggedPrivateKeyItems.data(id: id)
        guard let stored = try? JSONDecoder().decode(TaggedPrivateKey.self, from: data),
              stored.suite == metadata.suite, stored.privateKey == privateKey.bytes else {
            throw KeychainError.anotherPrivateKey
        }
        // Refuses metadata that is there.
        try taggedMetadataItems.add(try JSONEncoder().encode(metadata), id: id)
    }

    /// A key without metadata counts too: its metadata may still have to sync.
    private func requireNoTaggedItem(id: UUID) throws {
        try requireNoItem(in: taggedMetadataItems, id: id)
        try requireNoItem(in: taggedPrivateKeyItems, id: id)
    }

    /// One ID must not name both a P-256 identity and another one.
    private func requireNoItem(in items: KeychainItems, id: UUID) throws {
        do {
            _ = try items.data(id: id)
        } catch KeychainError.itemNotFound {
            return
        }
        throw KeychainError.duplicateItem
    }

    /// Save an IdentityKey
    private func saveIdentityKey(_ item: IdentityKeyChainItem) throws {
        // First, so that a refused key leaves no metadata behind.
        let privateKey = try item.privateKey.untaggedP256Bytes
        try saveIdentityMetadata(item)
        try savePrivateKey(privateKey, id: item.id)
    }

    /// Save IdentityKey metadata
    private func saveIdentityMetadata(_ item: IdentityKeyChainItem) throws {
        try addItem(
            try encodedMetadata(id: item.id, nickname: item.nickname, publicKey: item.publicKey),
            service: p256MetadataService, id: item.id
        )
    }
    
    /// Save the private key
    private func savePrivateKey(_ privateKey: Data, id: UUID) throws {
        try addItem(try encodedPrivateKey(privateKey), service: p256PrivateKeyService, id: id)
    }

    private func encodedMetadata(id: UUID, nickname: String, publicKey: String) throws -> Data {
        try JSONEncoder().encode(IdentityMetadataKeychainItem(id: id, nickname: nickname, publicKey: publicKey))
    }

    private func encodedPrivateKey(_ privateKey: Data) throws -> Data {
        try JSONEncoder().encode(PrivateKeyData(privateKey: privateKey))
    }

    private func addItem(_ data: Data, service: String, id: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecAttrSynchronizable as String: true
        ]

        let status = writes.add(query as CFDictionary)
        
        guard status != errSecDuplicateItem else {
            throw KeychainError.duplicateItem
        }
        
        guard status == errSecSuccess else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    /// Changes the data of an item in place, which leaves its other attributes as they are.
    private func updateItem(_ data: Data, service: String, id: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        let status = writes.update(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard status == errSecSuccess else {
            if status == errSecItemNotFound { throw KeychainError.itemNotFound }
            throw KeychainError.unhandledError(status: status)
        }
    }

    // MARK: - Replace

    func hasPrivateKey(id: UUID, isTagged: Bool) throws -> Bool {
        try storedData(service: isTagged ? taggedPrivateKeyItems.service : p256PrivateKeyService, id: id) != nil
    }

    /// Nothing is deleted. A delete would sync to the other devices, and a failed save after it would
    /// leave no key. The items that exist are updated in place, and put back if a later write fails.
    func replaceIdentity(id: UUID, nickname: String, publicKey: String, privateKey: PrivateKeyMaterial) throws {
        try requirePublicKey(publicKey, of: privateKey)
        let keyData = try encodedPrivateKey(try privateKey.untaggedP256Bytes)
        let metadataData = try encodedMetadata(id: id, nickname: nickname, publicKey: publicKey)
        try requireNoTaggedItem(id: id)

        let key = (service: p256PrivateKeyService, data: keyData,
                   previous: try storedData(service: p256PrivateKeyService, id: id))
        let metadata = (service: p256MetadataService, data: metadataData,
                        previous: try storedData(service: p256MetadataService, id: id))

        // An item that exists is written first, so that only an update ever has to be undone. With
        // both, the key is written last: the old one is then never overwritten unless everything
        // else succeeded, even if the restore fails too or the app is killed in between.
        let (first, second) = metadata.previous != nil ? (metadata, key) : (key, metadata)
        guard let original = first.previous else {
            return try createIdentity(id: id, nickname: nickname, publicKey: publicKey, privateKey: privateKey)
        }

        try updateItem(first.data, service: first.service, id: id)
        do {
            if second.previous == nil {
                try addItem(second.data, service: second.service, id: id)
            } else {
                try updateItem(second.data, service: second.service, id: id)
            }
        } catch {
            do {
                try updateItem(original, service: first.service, id: id)
            } catch {
                throw KeychainError.restoreFailed
            }
            throw error
        }
    }

    private func storedData(service: String, id: UUID) throws -> Data? {
        do {
            return try readRawKeychainData(service: service, account: id.uuidString)
        } catch KeychainError.itemNotFound {
            return nil
        }
    }

    // MARK: - Retrieve
    
    /// Retrieve all Identity metadata
    private func getAllIdentityMetadata() throws -> [IdentityMetadataKeychainItem] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: p256MetadataService,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        guard status == errSecSuccess else {
            if Self.meansNoItems(status, confirmation: { statusWithoutData(of: query) }) {
                return []
            }
            throw KeychainError.unhandledError(status: status)
        }
        
        guard let dataArray = result as? [Data] else {
            throw KeychainError.invalidData
        }
        
        let decoder = JSONDecoder()
        return try dataArray.map { data in
            try decoder.decode(IdentityMetadataKeychainItem.self, from: data)
        }
    }
    
    /// macOS can answer a query for all matches and their data with errSecParam instead of
    /// errSecItemNotFound when nothing matches. errSecParam alone does not say that, so it counts only
    /// if `confirmation`, the status of the same query without the data, finds nothing.
    /// Not private, for tests.
    static func meansNoItems(_ status: OSStatus, confirmation: () -> OSStatus) -> Bool {
        status == errSecItemNotFound || (status == errSecParam && confirmation() == errSecItemNotFound)
    }

    /// The status of `query` when it asks for attributes instead of data. It keeps
    /// `SynchronizableAny`, so that an item that was saved without sync still counts.
    private func statusWithoutData(of query: [String: Any]) -> OSStatus {
        var query = query
        query[kSecReturnData as String] = false
        query[kSecReturnAttributes as String] = true
        var result: AnyObject?
        return SecItemCopyMatching(query as CFDictionary, &result)
    }

    /// Retrieve all Identities
    func getAllIdentities() throws -> [Identity] {
        let metadataList = try getAllIdentityMetadata()
        let identities = metadataList.map { metadata in
            Identity(id: metadata.id, nickname: metadata.nickname, publicKey: metadata.publicKey)
        }
        return try identities + taggedMetadataItems.all().map(taggedIdentity)
    }
    
    /// Retrieve metadata for a specific ID
    fileprivate func getIdentityMetadata(id: UUID) throws -> IdentityMetadataKeychainItem {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: p256MetadataService,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnData as String: kCFBooleanTrue as Any, // Explicit CFBoolean
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny // Confirm cast
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        guard status == errSecSuccess else {
            if status == errSecItemNotFound {
                throw KeychainError.itemNotFound
            }
            throw KeychainError.unhandledError(status: status)
        }
        
        guard let data = result as? Data else {
            throw KeychainError.invalidData
        }
        
        let decoder = JSONDecoder()
        return try decoder.decode(IdentityMetadataKeychainItem.self, from: data)
    }

    func getIdentities(id: UUID) throws -> (p256: Identity?, tagged: Identity?) {
        var identities: (p256: Identity?, tagged: Identity?)
        do {
            let metadata = try getIdentityMetadata(id: id)
            identities.p256 = Identity(id: metadata.id, nickname: metadata.nickname, publicKey: metadata.publicKey)
        } catch KeychainError.itemNotFound {}
        do {
            identities.tagged = taggedIdentity(id: id, data: try taggedMetadataItems.data(id: id))
        } catch KeychainError.itemNotFound {}
        return identities
    }

    /// Metadata that a later version wrote differently still gives an identity, so that the user can
    /// see and delete it, and so that a space keeps it as its default.
    private func taggedIdentity(id: UUID, data: Data) -> Identity {
        guard let metadata = try? JSONDecoder().decode(TaggedMetadata.self, from: data), metadata.id == id else {
            return Identity(id: id, nickname: "Unknown Identity", publicKey: "", isReadOnly: true, isTagged: true)
        }
        return Identity(
            id: id, nickname: metadata.nickname, publicKey: metadata.publicKey,
            isReadOnly: !metadata.isUsable, isTagged: true
        )
    }

    /// Throws `cannotVerify` for an identity that this version can only show and delete.
    private func usableTaggedMetadata(id: UUID) throws -> TaggedMetadata {
        let data = try taggedMetadataItems.data(id: id)
        guard !taggedIdentity(id: id, data: data).isReadOnly else { throw ReadOnlyRecordError.cannotVerify }
        return try JSONDecoder().decode(TaggedMetadata.self, from: data)
    }

    /// Retrieve the private key. Another one with the same ID in the other store is not used.
    func getPrivateKey(id: UUID, isTagged: Bool) throws -> PrivateKeyMaterial {
        isTagged ? try getTaggedPrivateKey(id: id) : try getUntaggedPrivateKey(id: id)
    }

    /// Retrieve the private key of an Identity in a suite other than P-256
    private func getTaggedPrivateKey(id: UUID) throws -> PrivateKeyMaterial {
        let metadata = try usableTaggedMetadata(id: id)
        let key = try JSONDecoder().decode(TaggedPrivateKey.self, from: taggedPrivateKeyItems.data(id: id))
        // The two items sync on their own, so they can disagree.
        guard key.suite == metadata.suite, let suiteID = SignatureSuiteID(tag: key.suite, publicKeys: []) else {
            throw ReadOnlyRecordError.cannotVerify
        }
        let material = PrivateKeyMaterial(suiteID: suiteID, bytes: key.privateKey)
        // Nobody could verify what it signs as this identity.
        guard (try? material.publicKey) == metadata.publicKey else { throw ReadOnlyRecordError.cannotVerify }
        return material
    }

    /// Retrieve the private key of a P-256 Identity
    private func getUntaggedPrivateKey(id: UUID) throws -> PrivateKeyMaterial {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: p256PrivateKeyService,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        guard status == errSecSuccess else {
            if status == errSecItemNotFound {
                throw KeychainError.itemNotFound
            }
            if status == errSecAuthFailed {
                throw KeychainError.biometricAuthFailed
            }
            throw KeychainError.unhandledError(status: status)
        }
        
        guard let data = result as? Data else {
            throw KeychainError.invalidData
        }
        
        let decoder = JSONDecoder()
        let privateKeyData = try decoder.decode(PrivateKeyData.self, from: data)
        return PrivateKeyMaterial(suiteID: .p256V1, bytes: privateKeyData.privateKey)
    }
    
    // MARK: - Update
    
    /// Update the nickname of an IdentityKey
    func updateNickname(id: UUID, isTagged: Bool, newNickname: String) throws {
        if isTagged {
            let data = try taggedMetadataItems.data(id: id)
            // This version cannot tell what a read-only one should look like.
            guard !taggedIdentity(id: id, data: data).isReadOnly else { throw ReadOnlyRecordError.cannotVerify }
            try taggedMetadataItems.replace(try metadata(data, renamedTo: newNickname), id: id)
        } else {
            let data = try readRawKeychainData(service: p256MetadataService, account: id.uuidString)
            // Throws for metadata that cannot be read, which is left as it is.
            _ = try JSONDecoder().decode(IdentityMetadataKeychainItem.self, from: data)
            try updateItem(try metadata(data, renamedTo: newNickname), service: p256MetadataService, id: id)
        }
    }

    /// Changes nothing else, so that fields added by a later version stay.
    private func metadata(_ data: Data, renamedTo nickname: String) throws -> Data {
        guard var fields = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw KeychainError.invalidData
        }
        fields["nickname"] = nickname
        return try JSONSerialization.data(withJSONObject: fields)
    }

    // MARK: - Delete
    
    /// Delete the IdentityKey for a specific ID (both metadata and private key)
    func deleteIdentityKey(id: UUID, isTagged: Bool) throws {
        try deleteItems(in: isTagged ? taggedServices : p256Services, id: id)
    }

    /// Delete all IdentityKeys (both metadata and private keys)
    func deleteAllIdentityKeys() throws {
        try deleteItems(in: p256Services + taggedServices, id: nil)
    }

    private var p256Services: [String] { [p256MetadataService, p256PrivateKeyService] }
    private var taggedServices: [String] { [taggedMetadataItems.service, taggedPrivateKeyItems.service] }

    /// Deletes from every service, even after a failure, then throws the first failure. Items that
    /// do not exist are not a failure. A nil `id` deletes everything in the services.
    private func deleteItems(in services: [String], id: UUID?) throws {
        var failure: OSStatus?
        for service in services {
            var query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
            ]
            if let id { query[kSecAttrAccount as String] = id.uuidString }

            let status = writes.delete(query as CFDictionary)
            if status != errSecSuccess, status != errSecItemNotFound, failure == nil { failure = status }
        }
        if let failure { throw KeychainError.unhandledError(status: failure) }
    }
}

// MARK: - Private Helper

private struct PrivateKeyData: Codable {
    let privateKey: Data
}
// MARK: - Signing Extension

extension KeychainRepositoryImpl {
    
    /// Sign a message using the private key of the specified Identity
    /// - Parameters:
    ///   - message: The bytes to sign
    ///   - identity: The Identity to sign as
    /// - Returns: Base64-encoded signature string
    func signMessage(_ message: Data, as identity: Identity) throws -> String {
        // Retrieve the private key
        let privateKey = try getPrivateKey(id: identity.id, isTagged: identity.isTagged)

        // Generate signature
        let signature = try privateKey.signature(for: message).base64EncodedString()

        // The key can be another one: it syncs apart from the metadata, and `identity` may have been
        // read before it was replaced.
        guard isValidSignature(signature, for: message, publicKey: identity.publicKey) else {
            throw OwnSignatureInvalidError()
        }
        return signature
    }
    
    /// Core signature verification logic (private)
    private func verifyCore(_ signatureData: Data, for messageData: Data, jwkString: String) throws -> Bool {
        guard let publicKey = PublicKeyMaterial(jwkString) else {
            throw KeychainError.invalidData
        }
        return try publicKey.isValidSignature(signatureData, for: messageData)
    }

    /// Verify a signature (using a JWK public key string)
    func verifySignature(_ signature: String, for message: Data, withPublicKeyString publicKeyString: String) throws -> Bool {
        guard let signatureData = Data(base64Encoded: signature) else {
            throw KeychainError.invalidData
        }
        return try verifyCore(signatureData, for: message, jwkString: publicKeyString)
    }
}

extension KeychainRepositoryImpl {
    func migrateKey(id: UUID) throws {
        let oldMetadata = try getIdentityMetadata(id: id)

        // Read raw bytes from Keychain without JSON decoding
        let storedData = try readRawKeychainData(service: p256PrivateKeyService, account: id.uuidString)

        // Convert to raw representation (32 bytes) regardless of X963 or raw format
        let privateKey = PrivateKeyMaterial(suiteID: .p256V1, bytes: try resolveToRawPrivateKey(storedData))

        // Re-derive JWK public key from raw representation
        let newPublicKey = try privateKey.publicKey

        try deleteItems(in: p256Services, id: id)
        try saveIdentityKey(
            .init(
                id: oldMetadata.id,
                nickname: oldMetadata.nickname,
                privateKey: privateKey,
                publicKey: newPublicKey
            )
        )
    }

    /// Reads raw bytes from Keychain without JSON decoding
    private func readRawKeychainData(service: String, account: String) throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else {
            if status == errSecItemNotFound { throw KeychainError.itemNotFound }
            throw KeychainError.unhandledError(status: status)
        }
        guard let data = result as? Data else { throw KeychainError.invalidData }
        return data
    }

    /// Extracts the raw representation (32 bytes) from stored data in any format (X963, raw, JSON-wrapped)
    private func resolveToRawPrivateKey(_ storedData: Data) throws -> Data {
        // 1. Inside the JSON wrapper (handles both old and new formats)
        if let wrapper = try? JSONDecoder().decode(PrivateKeyData.self, from: storedData),
           let key = P256SignatureSuite.rawPrivateKey(fromRawOrX963: wrapper.privateKey) {
            return key
        }

        // 2. Plain bytes without JSON wrapper (legacy format)
        if let key = P256SignatureSuite.rawPrivateKey(fromRawOrX963: storedData) {
            return key
        }

        throw KeychainError.invalidData
    }
}
