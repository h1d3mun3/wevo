//
//  KeychainTaggedTests.swift
//  WevoTests
//

import Foundation
import Security
import Testing
@testable import Wevo

// Only on a simulator, like the tests of the stored format: some of these use the real names.
#if targetEnvironment(simulator)

/// Identities of suites other than P-256, stored apart so that older versions cannot see or
/// overwrite them (Decision 0009). Most use a suite that no version knows.
struct KeychainTaggedTests {
    private static let metadataService = "com.wevo.identitykeys.tagged.metadata"
    private static let privateKeyService = "com.wevo.identitykeys.tagged.privatekey"
    private static let untaggedServices = ["com.wevo.identitykeys.metadata", "com.wevo.identitykeys.privatekey"]

    private let id = UUID()

    private func makeServices() -> KeychainServices {
        KeychainServices(prefix: "WevoTests.\(UUID().uuidString)")
    }

    private func createUnknown(_ repo: KeychainRepositoryImpl) throws {
        try repo.createTaggedIdentity(
            id: id, nickname: "Alice", publicKey: "future key", suite: "future-v1", privateKey: Data([1, 2, 3])
        )
    }

    private func json(_ data: Data) throws -> [String: String]? {
        try JSONSerialization.jsonObject(with: data) as? [String: String]
    }

    /// The names and the format are permanent once released.
    @Test func testStoredFormat() throws {
        let repo = KeychainRepositoryImpl()
        defer { try? repo.deleteIdentityKey(id: id, isTagged: true) }
        try createUnknown(repo)

        #expect(try json(KeychainItems(service: Self.metadataService).data(id: id)) == [
            "id": id.uuidString, "nickname": "Alice", "publicKey": "future key", "suite": "future-v1"
        ])
        #expect(try json(KeychainItems(service: Self.privateKeyService).data(id: id)) == [
            "privateKey": "AQID", "suite": "future-v1"
        ])
        for service in Self.untaggedServices {
            #expect(throws: KeychainError.itemNotFound) { try KeychainItems(service: service).data(id: id) }
        }

        for service in [Self.metadataService, Self.privateKeyService] {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: id.uuidString,
                kSecReturnAttributes as String: true,
                kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            ]
            var result: AnyObject?
            try #require(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
            let item = try #require(result as? [String: Any])
            #expect(item[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlock as String)
            #expect(item[kSecAttrSynchronizable as String] as? Bool == true)
        }
    }

    @Test func testUnknownSuiteIsReadOnlyAndCannotBeUsed() throws {
        let services = makeServices()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteIdentityKey(id: id, isTagged: true) }
        try createUnknown(repo)
        let metadata = try KeychainItems(service: services.taggedMetadata).data(id: id)

        let identity = try repo.getIdentity(id: id)
        #expect(identity.isReadOnly)
        #expect(identity.publicKey == "future key")
        #expect(try repo.getAllIdentities().map(\.isReadOnly) == [true])
        #expect(throws: ReadOnlyRecordError.cannotVerify) { try repo.updateNickname(id: id, isTagged: true, newNickname: "Bob") }
        #expect(throws: ReadOnlyRecordError.cannotVerify) { try repo.getPrivateKey(id: id, isTagged: true) }
        #expect(throws: ReadOnlyRecordError.cannotVerify) { try repo.signMessage(Data("message".utf8), as: identity) }
        #expect(throws: KeychainError.itemNotFound) { try repo.migrateKey(id: id) }

        #expect(try KeychainItems(service: services.taggedMetadata).data(id: id) == metadata)
    }

    /// P-256 is never tagged, so a key found here must not be used as one.
    @Test func testTaggedP256IsReadOnly() throws {
        let repo = KeychainRepositoryImpl(services: makeServices())
        defer { try? repo.deleteIdentityKey(id: id, isTagged: true) }
        try repo.createTaggedIdentity(
            id: id, nickname: "Alice", publicKey: testKey("alice"), suite: "p256-v1", privateKey: P256KeyVector.privateKey
        )

        #expect(try repo.getIdentity(id: id).isReadOnly)
        #expect(throws: ReadOnlyRecordError.cannotVerify) { try repo.getPrivateKey(id: id, isTagged: true) }
    }

    @Test(arguments: SignatureSuiteID.allCases.filter { $0 != .p256V1 })
    func testKeyOfAnotherSuiteThanItsMetadataIsNotUsed(suiteID: SignatureSuiteID) throws {
        let services = makeServices()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteIdentityKey(id: id, isTagged: true) }
        try repo.createIdentity(id: id, nickname: "Alice", privateKey: .make(suiteID))
        let others = SignatureSuiteID.allCases.map(\.rawValue).filter { $0 != suiteID.rawValue } + ["future-v1"]

        for other in others {
            try KeychainItems(service: services.taggedPrivateKey).replace(
                Data(#"{"privateKey":"AQID","suite":"\#(other)"}"#.utf8), id: id
            )
            #expect(throws: ReadOnlyRecordError.cannotVerify, "\(other)") { try repo.getPrivateKey(id: id, isTagged: true) }
        }
    }

    /// The two items sync on their own, so the key of another identity can end up beside the metadata.
    @Test func testKeyThatDoesNotMatchThePublicKeyIsNotUsed() throws {
        let services = makeServices()
        let repo = KeychainRepositoryImpl(services: services)
        let otherID = UUID()
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Alice", privateKey: .make(.mldsa65V1))
        try repo.createIdentity(id: otherID, nickname: "Bob", privateKey: .make(.mldsa65V1))
        let keys = KeychainItems(service: services.taggedPrivateKey)
        let message = Data("message".utf8)
        let identity = try repo.getIdentity(id: id)
        #expect(throws: Never.self) { try repo.signMessage(message, as: identity) }

        for item in [try keys.data(id: otherID), Data(#"{"privateKey":"AQID","suite":"mldsa65-v1"}"#.utf8)] {
            try keys.replace(item, id: id)
            #expect(throws: ReadOnlyRecordError.cannotVerify) { try repo.getPrivateKey(id: id, isTagged: true) }
            #expect(throws: ReadOnlyRecordError.cannotVerify) { try repo.signMessage(message, as: identity) }
        }
        // It can still be shown, and deleted.
        #expect(try repo.getIdentity(id: id).nickname == "Alice")
    }

    @Test func testP256AndTaggedIdentitiesAreListedTogether() throws {
        let services = makeServices()
        let repo = KeychainRepositoryImpl(services: services)
        let p256ID = UUID()
        let unreadableID = UUID()
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: p256ID, nickname: "Bob", privateKey: .make(.p256V1))
        try createUnknown(repo)
        try KeychainItems(service: services.taggedMetadata).add(Data("{}".utf8), id: unreadableID)

        let identities = try repo.getAllIdentities()
        #expect(identities.map(\.isTagged) == [false, true, true])
        #expect(try !repo.getIdentity(id: p256ID).isTagged)
        #expect(try repo.getIdentity(id: id).isTagged)
        #expect(identities.first?.id == p256ID)
        #expect(Set(identities.map(\.id)) == [p256ID, id, unreadableID])
        #expect(identities.map(\.isReadOnly) == [false, true, true])
    }

    /// As a later version might write it. It is shown under the ID that it is stored with.
    @Test(arguments: ["{}", #"{"id":"00000000-0000-0000-0000-000000000000","nickname":"A","publicKey":"K","suite":"s"}"#])
    func testUnreadableIdentityIsReadOnlyAndCanBeDeleted(metadata: String) throws {
        let services = makeServices()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteIdentityKey(id: id, isTagged: true) }
        try KeychainItems(service: services.taggedPrivateKey).add(Data("{}".utf8), id: id)
        try KeychainItems(service: services.taggedMetadata).add(Data(metadata.utf8), id: id)

        for identity in [try repo.getIdentity(id: id), try #require(try repo.getAllIdentities().first)] {
            #expect(identity.id == id)
            #expect(identity.nickname == "Unknown Identity")
            #expect(identity.isReadOnly)
        }
        #expect(throws: ReadOnlyRecordError.cannotVerify) { try repo.getPrivateKey(id: id, isTagged: true) }
        #expect(throws: ReadOnlyRecordError.cannotVerify) { try repo.updateNickname(id: id, isTagged: true, newNickname: "Bob") }
        #expect(try KeychainItems(service: services.taggedMetadata).data(id: id) == Data(metadata.utf8))

        try repo.deleteIdentityKey(id: id, isTagged: true)
        #expect(try repo.getAllIdentities().isEmpty)
        #expect(try KeychainItems(service: services.taggedPrivateKey).all().isEmpty)
    }

    @Test func testOneIDCannotNameBothKinds() throws {
        let repo = KeychainRepositoryImpl(services: makeServices())
        let p256ID = UUID()
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: p256ID, nickname: "Bob", privateKey: .make(.p256V1))
        try createUnknown(repo)

        #expect(throws: KeychainError.duplicateItem) {
            try repo.createIdentity(id: id, nickname: "Bob", privateKey: .make(.p256V1))
        }
        #expect(throws: KeychainError.duplicateItem) {
            try repo.createTaggedIdentity(
                id: p256ID, nickname: "Alice", publicKey: "future key", suite: "future-v1", privateKey: Data()
            )
        }
        #expect(try repo.getAllIdentities().count == 2)
    }

    @Test func testFailedCreateLeavesNoPrivateKey() throws {
        let services = makeServices()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteIdentityKey(id: id, isTagged: true) }
        try KeychainItems(service: services.taggedMetadata).add(Data("{}".utf8), id: id)

        #expect(throws: KeychainError.duplicateItem) { try createUnknown(repo) }
        #expect(throws: KeychainError.itemNotFound) { try KeychainItems(service: services.taggedPrivateKey).data(id: id) }
    }

    @Test func testDeleteAllRemovesEveryKind() throws {
        let services = makeServices()
        let repo = KeychainRepositoryImpl(services: services)
        try repo.createIdentity(id: UUID(), nickname: "Bob", privateKey: .make(.p256V1))
        try createUnknown(repo)

        try repo.deleteAllIdentityKeys()

        for service in [services.p256Metadata, services.p256PrivateKey, services.taggedMetadata, services.taggedPrivateKey] {
            #expect(try KeychainItems(service: service).all().isEmpty, "\(service)")
        }
    }

    /// Sync can bring together one ID that two devices used for different kinds.
    @Test(arguments: [false, true])
    func testDeleteLeavesTheOtherKindWithTheSameID(isTagged: Bool) throws {
        let services = makeServices()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteAllIdentityKeys() }
        for service in [services.p256Metadata, services.p256PrivateKey, services.taggedMetadata, services.taggedPrivateKey] {
            try KeychainItems(service: service).add(Data("{}".utf8), id: id)
        }

        try repo.deleteIdentityKey(id: id, isTagged: isTagged)

        for service in [services.p256Metadata, services.p256PrivateKey] {
            #expect(try KeychainItems(service: service).all().count == (isTagged ? 1 : 0), "\(service)")
        }
        for service in [services.taggedMetadata, services.taggedPrivateKey] {
            #expect(try KeychainItems(service: service).all().count == (isTagged ? 0 : 1), "\(service)")
        }
    }

    @Test func testDeleteRemovesTheKeyAndTheMetadata() throws {
        let services = makeServices()
        let repo = KeychainRepositoryImpl(services: services)
        try createUnknown(repo)

        try repo.deleteIdentityKey(id: id, isTagged: true)

        for service in [services.taggedMetadata, services.taggedPrivateKey] {
            #expect(throws: KeychainError.itemNotFound) { try KeychainItems(service: service).data(id: id) }
        }
    }
}

#endif
