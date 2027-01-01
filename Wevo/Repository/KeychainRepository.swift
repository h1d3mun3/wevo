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
}

protocol KeychainRepository {
    func createIdentity(id: UUID, nickname: String, privateKey: PrivateKeyMaterial) throws
    func getAllIdentities() throws -> [Identity]
    func getIdentity(id: UUID) throws -> Identity
    /// Every identity with this ID: sync can bring together a P-256 one and a tagged one.
    func getIdentities(id: UUID) throws -> [Identity]
    func getPrivateKey(id: UUID) throws -> PrivateKeyMaterial
    func updateNickname(id: UUID, newNickname: String) throws
    func deleteIdentityKey(id: UUID, isTagged: Bool) throws
    func deleteAllIdentityKeys() throws
    func migrateKey(id: UUID) throws
    func signMessage(_ message: String, withIdentityId identityId: UUID) throws -> String
    func verifySignature(_ signature: String, for message: String, withPublicKeyString publicKeyString: String) throws -> Bool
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
    func createIdentity(id: UUID, nickname: String, privateKey: PrivateKeyMaterial) throws {
        let publicKey = try privateKey.publicKey

        guard privateKey.suiteID == .p256V1 else {
            try createTaggedIdentity(
                id: id, nickname: nickname, publicKey: publicKey,
                suite: privateKey.suiteID.rawValue, privateKey: privateKey.bytes
            )
            return
        }
        try requireNoItem(in: taggedMetadataItems, id: id)

        let item = IdentityKeyChainItem(
            id: id,
            nickname: nickname,
            privateKey: privateKey,
            publicKey: publicKey
        )
        try saveIdentityKey(item)
    }

    /// Create an Identity in a suite other than P-256. Not private, so that tests can store a suite
    /// that this version does not know.
    func createTaggedIdentity(id: UUID, nickname: String, publicKey: String, suite: String, privateKey: Data) throws {
        try requireNoItem(in: KeychainItems(service: p256MetadataService), id: id)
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
        let encoder = JSONEncoder()
        let metadata = IdentityMetadataKeychainItem(
            id: item.id,
            nickname: item.nickname,
            publicKey: item.publicKey
        )
        let metadataData = try encoder.encode(metadata)
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: p256MetadataService,
            kSecAttrAccount as String: item.id.uuidString,
            kSecValueData as String: metadataData,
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
    
    /// Save the private key
    private func savePrivateKey(_ privateKey: Data, id: UUID) throws {
        let encoder = JSONEncoder()
        let privateKeyData = try encoder.encode(PrivateKeyData(privateKey: privateKey))
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: p256PrivateKeyService,
            kSecAttrAccount as String: id.uuidString,
            kSecValueData as String: privateKeyData,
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

    func getIdentity(id: UUID) throws -> Identity {
        do {
            let metadata = try getIdentityMetadata(id: id)
            return Identity(id: metadata.id, nickname: metadata.nickname, publicKey: metadata.publicKey)
        } catch KeychainError.itemNotFound {
            return taggedIdentity(id: id, data: try taggedMetadataItems.data(id: id))
        }
    }

    func getIdentities(id: UUID) throws -> [Identity] {
        var identities: [Identity] = []
        do {
            let metadata = try getIdentityMetadata(id: id)
            identities.append(Identity(id: metadata.id, nickname: metadata.nickname, publicKey: metadata.publicKey))
        } catch KeychainError.itemNotFound {}
        do {
            identities.append(taggedIdentity(id: id, data: try taggedMetadataItems.data(id: id)))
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

    /// Retrieve the private key
    func getPrivateKey(id: UUID) throws -> PrivateKeyMaterial {
        do {
            return try getUntaggedPrivateKey(id: id)
        } catch KeychainError.itemNotFound {
            let metadata = try usableTaggedMetadata(id: id)
            let key = try JSONDecoder().decode(TaggedPrivateKey.self, from: taggedPrivateKeyItems.data(id: id))
            // The two items sync on their own, so they can disagree.
            guard key.suite == metadata.suite, let suiteID = SignatureSuiteID(tag: key.suite, publicKeys: []) else {
                throw ReadOnlyRecordError.cannotVerify
            }
            return PrivateKeyMaterial(suiteID: suiteID, bytes: key.privateKey)
        }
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
    
    /// Retrieve the IdentityKey for a specific ID
    private func getIdentityKey(id: UUID) throws -> IdentityKeyChainItem {
        let metadata = try getIdentityMetadata(id: id)
        let privateKey = try getPrivateKey(id: id)
        
        return IdentityKeyChainItem(
            id: metadata.id,
            nickname: metadata.nickname,
            privateKey: privateKey,
            publicKey: metadata.publicKey
        )
    }

    // MARK: - Update
    
    /// Update the nickname of an IdentityKey
    func updateNickname(id: UUID, newNickname: String) throws {
        let existingMetadata: IdentityMetadataKeychainItem
        do {
            existingMetadata = try getIdentityMetadata(id: id)
        } catch KeychainError.itemNotFound {
            return try updateTaggedNickname(id: id, newNickname: newNickname)
        }

        let encoder = JSONEncoder()
        let updatedMetadata = IdentityMetadataKeychainItem(
            id: id,
            nickname: newNickname,
            publicKey: existingMetadata.publicKey
        )
        let metadataData = try encoder.encode(updatedMetadata)

        // Add synchronization flag to search criteria
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: p256MetadataService,
            kSecAttrAccount as String: id.uuidString,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny // Required
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: metadataData
        ]

        let status = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)

        guard status == errSecSuccess else {
            if status == errSecItemNotFound {
                throw KeychainError.itemNotFound
            }
            throw KeychainError.unhandledError(status: status)
        }
    }
    
    private func updateTaggedNickname(id: UUID, newNickname: String) throws {
        // Writing back a read-only one would drop anything that a later version stored with it.
        let metadata = try usableTaggedMetadata(id: id)
        let updated = TaggedMetadata(
            id: metadata.id, nickname: newNickname, publicKey: metadata.publicKey, suite: metadata.suite
        )
        try taggedMetadataItems.replace(try JSONEncoder().encode(updated), id: id)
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
    
    /// Sign a String using the private key of the specified Identity
    /// - Parameters:
    ///   - message: The string to sign
    ///   - identityId: ID of the Identity to use
    /// - Returns: Base64-encoded signature string
    func signMessage(_ message: String, withIdentityId identityId: UUID) throws -> String {
        // Retrieve the private key
        let privateKey = try getPrivateKey(id: identityId)

        // Convert message to Data
        guard let messageData = message.data(using: .utf8) else {
            throw KeychainError.invalidData
        }

        // Generate signature
        let signature = try privateKey.signature(for: messageData)

        return signature.base64EncodedString()
    }
    
    /// Core signature verification logic (private)
    private func verifyCore(_ signatureData: Data, for messageData: Data, jwkString: String) throws -> Bool {
        guard let publicKey = PublicKeyMaterial(jwkString) else {
            throw KeychainError.invalidData
        }
        return try publicKey.isValidSignature(signatureData, for: messageData)
    }

    /// Verify a signature (public key retrieved from Identity ID)
    func verifySignature(_ signature: String, for message: String, withIdentityId identityId: UUID) throws -> Bool {
        let identity = try getIdentity(id: identityId)
        return try verifySignature(signature, for: message, withPublicKeyString: identity.publicKey)
    }

    /// Verify a signature (using a JWK public key string)
    func verifySignature(_ signature: String, for message: String, withPublicKeyString publicKeyString: String) throws -> Bool {
        guard let signatureData = Data(base64Encoded: signature) else {
            throw KeychainError.invalidData
        }
        guard let messageData = message.data(using: .utf8) else {
            throw KeychainError.invalidData
        }
        return try verifyCore(signatureData, for: messageData, jwkString: publicKeyString)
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
