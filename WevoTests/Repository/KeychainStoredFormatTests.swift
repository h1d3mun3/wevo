//
//  KeychainStoredFormatTests.swift
//  WevoTests
//

import Foundation
import Security
import Testing
@testable import Wevo

// Only on a simulator, whose Keychain holds nothing real. On a Mac these would write to the user's
// own iCloud Keychain.
#if targetEnvironment(simulator)

/// What is in the Keychain, byte for byte. Devices with other app versions read the same items
/// through iCloud Keychain, so neither the bytes nor the attributes may change.
///
/// Unlike the rest of the suite, these use the real service names.
extension KeychainRepositoryTests {
    private static let metadataService = "com.wevo.identitykeys.metadata"
    private static let privateKeyService = "com.wevo.identitykeys.privatekey"

    /// The JSON that releases store around a private key.
    nonisolated private static func wrapped(_ key: Data) -> Data {
        Data(#"{"privateKey":"\#(key.base64EncodedString().replacingOccurrences(of: "/", with: #"\/"#))"}"#.utf8)
    }

    private func storedItem(service: String, id: UUID) throws -> [String: Any] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnData as String: true,
            kSecReturnAttributes as String: true,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
        ]
        var result: AnyObject?
        try #require(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
        return try #require(result as? [String: Any])
    }

    private func storedData(service: String, id: UUID) throws -> Data {
        try #require(try storedItem(service: service, id: id)[kSecValueData as String] as? Data)
    }

    /// Writes an identity as an earlier build left it, without going through the repository.
    private func storeIdentity(id: UUID, publicKey: String, privateKeyItem: Data) throws {
        let metadata = try JSONSerialization.data(
            withJSONObject: ["id": id.uuidString, "nickname": "Alice", "publicKey": publicKey]
        )
        for (service, data) in [(Self.metadataService, metadata), (Self.privateKeyService, privateKeyItem)] {
            let item: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: id.uuidString,
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
                kSecAttrSynchronizable as String: true,
            ]
            try #require(SecItemAdd(item as CFDictionary, nil) == errSecSuccess)
        }
    }

    private func create(_ repo: KeychainRepositoryImpl, id: UUID, privateKey: Data) throws {
        try repo.createIdentity(id: id, nickname: "Alice", privateKey: PrivateKeyMaterial(suiteID: .p256V1, bytes: privateKey))
    }

    private func privateKey(_ repo: KeychainRepositoryImpl, id: UUID) throws -> Data {
        let key = try repo.getPrivateKey(id: id, isTagged: false)
        #expect(key.suiteID == .p256V1)
        return key.bytes
    }

    @Test func testCreateStoresTheReleasedFormat() throws {
        let repo = KeychainRepositoryImpl()
        let id = UUID()
        defer { try? repo.deleteIdentityKey(id: id, isTagged: false) }

        try create(repo, id: id, privateKey: P256KeyVector.privateKey)

        #expect(try storedData(service: Self.privateKeyService, id: id) == Self.wrapped(P256KeyVector.privateKey))

        let metadata = try JSONSerialization.jsonObject(with: storedData(service: Self.metadataService, id: id))
        #expect(metadata as? [String: String] == [
            "id": id.uuidString, "nickname": "Alice", "publicKey": P256KeyVector.jwk,
        ])

        for service in [Self.privateKeyService, Self.metadataService] {
            let item = try storedItem(service: service, id: id)
            #expect(item[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlock as String)
            #expect(item[kSecAttrSynchronizable as String] as? Bool == true)
        }
    }

    /// Using a key, or renaming its identity, leaves the stored private key as it is.
    @Test func testExistingKeyIsUsedWithoutBeingRewritten() throws {
        let repo = KeychainRepositoryImpl()
        let id = UUID()
        defer { try? repo.deleteIdentityKey(id: id, isTagged: false) }
        // An untagged key shows that the public key is not derived and written again.
        let publicKey = P256KeyVector.otherVerifiableSpellings[0]
        try storeIdentity(id: id, publicKey: publicKey, privateKeyItem: Self.wrapped(P256KeyVector.privateKey))
        let privateKeyItem = try storedItem(service: Self.privateKeyService, id: id) as NSDictionary
        let metadataItem = try storedItem(service: Self.metadataService, id: id) as NSDictionary

        #expect(try privateKey(repo, id: id) == P256KeyVector.privateKey)
        let signature = try repo.signMessage(Data("message".utf8), as: repo.getIdentity(id: id))
        #expect(try repo.verifySignature(signature, for: Data("message".utf8), withPublicKeyString: publicKey))
        #expect(try repo.verifySignature(signature, for: Data("message".utf8), withIdentityId: id))
        #expect(try repo.getIdentity(id: id).publicKey == publicKey)
        #expect(try repo.getAllIdentities().contains { $0.id == id && $0.publicKey == publicKey })

        #expect(try storedItem(service: Self.privateKeyService, id: id) as NSDictionary == privateKeyItem)
        #expect(try storedItem(service: Self.metadataService, id: id) as NSDictionary == metadataItem)

        try repo.updateNickname(id: id, isTagged: false, newNickname: "Bob")
        #expect(try repo.getIdentity(id: id).publicKey == publicKey)
        #expect(try storedItem(service: Self.privateKeyService, id: id) as NSDictionary == privateKeyItem)
    }

    /// The one place that converts a stored key. No code in the app calls it today.
    @Test(arguments: [
        wrapped(P256KeyVector.privateKey),
        wrapped(P256KeyVector.x963PrivateKey),
        P256KeyVector.x963PrivateKey,
        P256KeyVector.privateKey,
    ])
    func testMigrateKeyReadsEveryLegacyFormat(privateKeyItem: Data) throws {
        let repo = KeychainRepositoryImpl()
        let id = UUID()
        defer { try? repo.deleteIdentityKey(id: id, isTagged: false) }
        try storeIdentity(id: id, publicKey: P256KeyVector.x963Base64, privateKeyItem: privateKeyItem)
        #expect(try repo.getIdentity(id: id).publicKey == P256KeyVector.x963Base64)

        try repo.migrateKey(id: id)

        #expect(try storedData(service: Self.privateKeyService, id: id) == Self.wrapped(P256KeyVector.privateKey))
        #expect(try repo.getIdentity(id: id).publicKey == P256KeyVector.jwk)
        #expect(try repo.getIdentity(id: id).nickname == "Alice")
    }

    @Test func testMigrateKeyLeavesUnreadableKeyInPlace() throws {
        let repo = KeychainRepositoryImpl()
        let id = UUID()
        defer { try? repo.deleteIdentityKey(id: id, isTagged: false) }
        let unreadable = Self.wrapped(Data(repeating: 1, count: 16))
        try storeIdentity(id: id, publicKey: P256KeyVector.x963Base64, privateKeyItem: unreadable)

        #expect(throws: KeychainError.invalidData) { try repo.migrateKey(id: id) }

        #expect(try storedData(service: Self.privateKeyService, id: id) == unreadable)
        #expect(try repo.getIdentity(id: id).publicKey == P256KeyVector.x963Base64)
    }

    /// Reading returns the stored bytes even when signing cannot use them. Nothing converts them on
    /// the way.
    @Test func testX963KeyIsReadAsStoredAndCannotSign() throws {
        let repo = KeychainRepositoryImpl()
        let id = UUID()
        defer { try? repo.deleteIdentityKey(id: id, isTagged: false) }
        try storeIdentity(
            id: id, publicKey: P256KeyVector.x963Base64, privateKeyItem: Self.wrapped(P256KeyVector.x963PrivateKey)
        )

        #expect(try privateKey(repo, id: id) == P256KeyVector.x963PrivateKey)
        #expect(throws: (any Error).self) { try repo.signMessage(Data("message".utf8), as: repo.getIdentity(id: id)) }
    }

    @Test(arguments: SignatureSuiteID.allCases.filter { $0 != .p256V1 })
    func testAnotherSuiteIsStoredAndUsedAsTagged(suiteID: SignatureSuiteID) throws {
        let repo = KeychainRepositoryImpl()
        let id = UUID()
        let key = try PrivateKeyMaterial.make(suiteID)
        defer { try? repo.deleteIdentityKey(id: id, isTagged: true) }

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)

        #expect(try repo.getPrivateKey(id: id, isTagged: true) == key)
        try repo.updateNickname(id: id, isTagged: true, newNickname: "Bob")
        let identity = try repo.getIdentity(id: id)
        #expect(identity.nickname == "Bob")
        #expect(try identity.publicKey == key.publicKey)
        #expect(!identity.isReadOnly)
        let signature = try repo.signMessage(Data("message".utf8), as: repo.getIdentity(id: id))
        #expect(try repo.verifySignature(signature, for: Data("message".utf8), withIdentityId: id))
        for service in [Self.metadataService, Self.privateKeyService] {
            #expect(throws: KeychainError.itemNotFound) { try KeychainItems(service: service).data(id: id) }
        }
    }

    @Test func testCreateRejectsInvalidPrivateKeyWithoutStoring() {
        let repo = KeychainRepositoryImpl()
        for key in [Data(), Data(repeating: 1, count: 16), P256KeyVector.x963PrivateKey] {
            let id = UUID()
            #expect(throws: (any Error).self) { try create(repo, id: id, privateKey: key) }
            #expect(throws: KeychainError.itemNotFound) { try repo.getIdentity(id: id) }
            #expect(throws: KeychainError.itemNotFound) { try repo.getPrivateKey(id: id, isTagged: false) }
        }
    }
}

#endif
