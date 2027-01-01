//
//  KeychainReplaceTests.swift
//  WevoTests
//

import Foundation
import Security
import Testing
@testable import Wevo

// Only on a simulator, like the other tests that write to the Keychain.
#if targetEnvironment(simulator)

/// Replacing an identity by import, when the Keychain refuses a write.
struct KeychainReplaceTests {
    private let services = KeychainServices(prefix: "WevoTests.\(UUID().uuidString)")
    private let passphrase = "pass1234abcd"
    private let oldKey = try! PrivateKeyMaterial.make(.p256V1)

    /// Refuses to add or update the items of one service.
    private func failingWrites(_ service: String) -> KeychainWrites {
        func isRefused(_ query: CFDictionary) -> Bool {
            (query as NSDictionary)[kSecAttrService as String] as? String == service
        }
        var writes = KeychainWrites()
        let system = writes
        writes.add = { isRefused($0) ? errSecNotAvailable : system.add($0) }
        writes.update = { isRefused($0) ? errSecNotAvailable : system.update($0, $1) }
        return writes
    }

    private func importing(
        id: UUID, into repo: KeychainRepositoryImpl
    ) throws -> Data {
        let (export, privateKey) = try ImportIdentityFromExportUseCaseTests.makeEncryptedExport(
            id: id, nickname: "New Key", passphrase: passphrase
        )
        try ImportIdentityFromExportUseCaseImpl(keychainRepository: repo)
            .execute(exportData: export, passphrase: passphrase, overwriteConfirmed: true)
        return privateKey
    }

    private func expectOriginal(id: UUID) throws {
        let repo = KeychainRepositoryImpl(services: services)
        let identity = try repo.getIdentity(id: id)
        #expect(identity.nickname == "Old Key")
        #expect(identity.publicKey == (try oldKey.publicKey))
        #expect(try repo.getPrivateKey(id: id, isTagged: false) == oldKey)
    }

    @Test(arguments: [true, false])
    func testAFailedReplacementKeepsTheOriginal(refusingThePrivateKey: Bool) throws {
        let id = UUID()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Old Key", privateKey: oldKey)
        let failing = KeychainRepositoryImpl(services: services, writes: failingWrites(
            refusingThePrivateKey ? services.p256PrivateKey : services.p256Metadata
        ))

        #expect(throws: ImportIdentityFromExportUseCaseError.replacementFailed) { try importing(id: id, into: failing) }

        try expectOriginal(id: id)
    }

    /// A delete that fails must not leave the new metadata beside the old key.
    @Test func testAReplacementDoesNotDependOnDeleting() throws {
        let id = UUID()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Old Key", privateKey: oldKey)
        var writes = KeychainWrites()
        writes.delete = { _ in errSecNotAvailable }

        let newKey = try importing(id: id, into: KeychainRepositoryImpl(services: services, writes: writes))

        #expect(try repo.getIdentity(id: id).nickname == "New Key")
        #expect(try repo.getPrivateKey(id: id, isTagged: false).bytes == newKey)
        #expect(try repo.getIdentity(id: id).publicKey == (try repo.getPrivateKey(id: id, isTagged: false).publicKey))
    }

    @Test func testAFailedRestoreIsReported() throws {
        let id = UUID()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Old Key", privateKey: oldKey)
        // The metadata is written, then nothing else can be, its restore included.
        var writes = KeychainWrites()
        let system = writes
        var updates = 0
        writes.update = { query, attributes in
            updates += 1
            return updates == 1 ? system.update(query, attributes) : errSecNotAvailable
        }

        #expect(throws: ImportIdentityFromExportUseCaseError.replacementIncomplete) {
            try importing(id: id, into: KeychainRepositoryImpl(services: services, writes: writes))
        }

        #expect(updates == 3)
        #expect(try repo.getPrivateKey(id: id, isTagged: false) == oldKey)
    }

    /// So that the old key is still there if the app is killed between the two writes.
    @Test func testThePrivateKeyIsWrittenLast() throws {
        let id = UUID()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Old Key", privateKey: oldKey)
        var writes = KeychainWrites()
        let system = writes
        var updated: [String] = []
        writes.update = { query, attributes in
            updated.append((query as NSDictionary)[kSecAttrService as String] as? String ?? "")
            return system.update(query, attributes)
        }

        _ = try importing(id: id, into: KeychainRepositoryImpl(services: services, writes: writes))

        #expect(updated == [services.p256Metadata, services.p256PrivateKey])
    }

    /// Sync can bring one item of an identity before the other.
    @Test(arguments: [true, false])
    func testAReplacementWithOneItemMissing(hasMetadata: Bool) throws {
        let id = UUID()
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Old Key", privateKey: oldKey)
        let missing = hasMetadata ? services.p256PrivateKey : services.p256Metadata
        let kept = hasMetadata ? services.p256Metadata : services.p256PrivateKey
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: missing,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        try #require(SecItemDelete(query as CFDictionary) == errSecSuccess)
        let before = try KeychainItems(service: kept).data(id: id)

        let failing = KeychainRepositoryImpl(services: services, writes: failingWrites(missing))
        #expect(throws: ImportIdentityFromExportUseCaseError.replacementFailed) { try importing(id: id, into: failing) }
        #expect(try KeychainItems(service: kept).data(id: id) == before)
        #expect(throws: KeychainError.itemNotFound) { try KeychainItems(service: missing).data(id: id) }

        let newKey = try importing(id: id, into: repo)
        #expect(try repo.getPrivateKey(id: id, isTagged: false).bytes == newKey)
        #expect(try repo.getIdentity(id: id).publicKey == (try repo.getPrivateKey(id: id, isTagged: false).publicKey))
    }

    @Test func testAFailedCreateLeavesNoMetadata() throws {
        let failing = KeychainRepositoryImpl(services: services, writes: failingWrites(services.p256PrivateKey))
        defer { try? KeychainRepositoryImpl(services: services).deleteAllIdentityKeys() }

        #expect(throws: (any Error).self) { try failing.createIdentity(id: UUID(), nickname: "Alice", privateKey: oldKey) }

        #expect(try failing.getAllIdentities().isEmpty)
    }
}

#endif
