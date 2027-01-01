//
//  ImportTaggedIdentityTests.swift
//  WevoTests
//

import CryptoKit
import Foundation
import Testing
@testable import Wevo

/// Importing the version 2 file of an ML-DSA identity. What the file says is checked first.
struct ImportTaggedIdentityTests {
    private let keychain = MockKeychainRepository()

    private func importing(_ export: IdentityEncryptedExport) throws {
        try ImportIdentityFromExportUseCaseImpl(keychainRepository: keychain)
            .execute(exportData: export, passphrase: TaggedIdentityFile.passphrase, overwriteConfirmed: false)
    }

    private func read(_ export: IdentityEncryptedExport) throws -> IdentityEncryptedExport {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("v2-\(UUID()).wevo-identity")
        try encoder.encode(export).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try ImportIdentityFromExportUseCaseImpl(keychainRepository: keychain).readFromFile(url: url)
    }

    @Test func testImportsTheKeyAsItWasStored() throws {
        let key = try PrivateKeyMaterial.make(.mldsa65V1)
        let export = try read(TaggedIdentityFile.make(key: key))

        try importing(export)

        #expect(keychain.createdIdentityID == export.id)
        #expect(keychain.createdNickname == "Alice")
        #expect(keychain.createdPublicKey == (try key.publicKey))
        #expect(keychain.createdPrivateKey == key)
    }

    @Test func testAVersionThatDoesNotFitThePublicKeyIsUnreadable() throws {
        let mldsa = try PrivateKeyMaterial.make(.mldsa65V1), p256 = try PrivateKeyMaterial.make(.p256V1)
        for export in [try TaggedIdentityFile.make(version: 1, key: mldsa), try TaggedIdentityFile.make(key: p256)] {
            #expect(throws: ImportFileError.unreadable) { try read(export) }
            // Without the check on reading.
            #expect(throws: ImportFileError.unreadable) { try importing(export) }
        }
        #expect(!keychain.createIdentityCalled)
    }

    /// The public key and the version are not encrypted, so they can have been changed.
    @Test func testAnotherPrivateKeyThanStatedIsRefused() throws {
        let key = try PrivateKeyMaterial.make(.mldsa65V1)
        let seed = Data(key.bytes.prefix(32))
        for bytes in [P256.Signing.PrivateKey().rawRepresentation, seed, Data()] {
            let export = try TaggedIdentityFile.make(key: PrivateKeyMaterial(suiteID: .mldsa65V1, bytes: bytes), publicKey: key.publicKey)
            #expect(throws: ImportIdentityFromExportUseCaseError.invalidPrivateKeyFormat) { try importing(export) }
        }
        for publicKey in [SignedMessageV2Vectors.shared.keys[0].publicKey, "any text"] {
            let export = try TaggedIdentityFile.make(key: key, publicKey: publicKey)
            #expect(throws: ImportIdentityFromExportUseCaseError.publicKeyMismatch) { try importing(export) }
        }
        #expect(!keychain.createIdentityCalled)
    }

    /// Sync can add an identity after the first look, and that look can fail.
    @Test func testAnIDThatTurnsOutToBeInUseIsRefusedWithItsReason() throws {
        let key = try PrivateKeyMaterial.make(.mldsa65V1)
        let export = try TaggedIdentityFile.make(key: key)
        func identity(_ publicKey: String, isTagged: Bool = true) -> Identity {
            Identity(id: export.id, nickname: "Bob", publicKey: publicKey, isTagged: isTagged)
        }
        let cases: [(added: [Identity], error: ImportIdentityFromExportUseCaseError)] = [
            ([identity(testKey("bob"), isTagged: false)], .existingIdentityCannotBeReplaced),
            ([identity(try key.publicKey)], .alreadyOnThisDevice),
            ([identity(SignedMessageV2Vectors.shared.keys[0].publicKey)], .anotherKeyWouldBeLost),
            // A private key whose metadata has still to sync.
            ([], .anotherPrivateKeyExists),
        ]
        keychain.getPrivateKeyResult = key
        for item in cases {
            keychain.getAllIdentitiesResult = []
            keychain.onCreateIdentity = { [keychain] in
                keychain.getAllIdentitiesResult = item.added
                throw KeychainError.duplicateItem
            }
            #expect(throws: item.error) { try importing(export) }
        }
    }

    @Test func testMessagesSayWhatToDo() {
        #expect(ImportIdentityFromExportUseCaseError.alreadyOnThisDevice.localizedDescription.contains("already on this device"))
        #expect(ImportIdentityFromExportUseCaseError.anotherKeyWouldBeLost.localizedDescription.contains("you lose its present key"))
        #expect(ImportIdentityFromExportUseCaseError.mustBeDeletedFirst.localizedDescription.contains("Delete it first"))
        #expect(ImportIdentityFromExportUseCaseError.anotherPrivateKeyExists.localizedDescription.contains("Nothing was changed"))
    }
}

/// A `.wevo-identity` envelope as the app writes it, or with a part that does not fit the others.
enum TaggedIdentityFile {
    static let passphrase = "pass1234abcd"

    static func make(
        version: Int = 2, id: UUID = UUID(), key: PrivateKeyMaterial, publicKey: String? = nil
    ) throws -> IdentityEncryptedExport {
        let (salt, sealed) = try IdentityExportCrypto.encrypt(key.bytes, passphrase: passphrase)
        return IdentityEncryptedExport(
            version: version, id: id, nickname: "Alice", publicKey: try publicKey ?? key.publicKey, exportedAt: .now,
            kdf: IdentityEncryptedExport.kdfName, iterations: IdentityExportCrypto.iterations,
            salt: salt.base64EncodedString(), sealed: sealed.base64EncodedString()
        )
    }
}

// Only on a simulator, like the other tests that write to the Keychain.
#if targetEnvironment(simulator)

/// The same, where the ID of the file is already in use. A tagged identity is never replaced.
struct ImportTaggedIdentityOverExistingTests {
    private let services = KeychainServices(prefix: "WevoTests.\(UUID().uuidString)")
    private let id = UUID()
    private let key = try! PrivateKeyMaterial.make(.mldsa65V1)

    private var repo: KeychainRepositoryImpl { KeychainRepositoryImpl(services: services) }
    private var allItems: [KeychainItems] {
        [services.p256Metadata, services.p256PrivateKey, services.taggedMetadata, services.taggedPrivateKey]
            .map { KeychainItems(service: $0) }
    }

    private func importFile(overwriteConfirmed: Bool = false) throws {
        try ImportIdentityFromExportUseCaseImpl(keychainRepository: repo).execute(
            exportData: TaggedIdentityFile.make(id: id, key: key),
            passphrase: TaggedIdentityFile.passphrase, overwriteConfirmed: overwriteConfirmed
        )
    }

    private func expectRefused(with error: ImportIdentityFromExportUseCaseError, _ comment: Comment? = nil) throws {
        let before = allItems.map { try? $0.data(id: id) }
        for confirmed in [false, true] {
            #expect(throws: error, comment) { try importFile(overwriteConfirmed: confirmed) }
        }
        #expect(allItems.map { try? $0.data(id: id) } == before, comment)
    }

    private func expectUsable() throws {
        let identity = try repo.getIdentity(id: id)
        #expect(identity.nickname == "Alice")
        #expect(identity.publicKey == (try key.publicKey))
        #expect(identity.isTagged && !identity.isReadOnly)
        #expect(try repo.getPrivateKey(id: id, isTagged: true) == key)
        #expect(throws: Never.self) { try repo.signMessage(Data("message".utf8), as: identity) }
    }

    /// From one device to another, with the real export.
    @Test func testAnExportedIdentityCanBeImported() throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)
        let url = try ExportIdentityUseCaseImpl(keychainRepository: repo)
            .execute(identity: repo.getIdentity(id: id), passphrase: TaggedIdentityFile.passphrase)
        defer { try? FileManager.default.removeItem(at: url) }
        try repo.deleteAllIdentityKeys()

        let useCase = ImportIdentityFromExportUseCaseImpl(keychainRepository: repo)
        try useCase.execute(
            exportData: useCase.readFromFile(url: url), passphrase: TaggedIdentityFile.passphrase, overwriteConfirmed: false
        )

        try expectUsable()
        #expect(throws: KeychainError.itemNotFound) { try allItems[0].data(id: id) }
        #expect(throws: KeychainError.itemNotFound) { try allItems[1].data(id: id) }
    }

    /// The other direction is in `KeychainSameIDTests`. Either item alone counts: the other may still
    /// have to sync. It counts too if it cannot be read.
    @Test(arguments: [[0, 1], [0], [1]], [false, true])
    func testAnIDOfAP256IdentityIsRefused(stored: [Int], isReadable: Bool) throws {
        defer { try? repo.deleteAllIdentityKeys() }
        let other = KeychainServices(prefix: "WevoTests.\(UUID().uuidString)")
        let otherRepo = KeychainRepositoryImpl(services: other)
        defer { try? otherRepo.deleteAllIdentityKeys() }
        try otherRepo.createIdentity(id: id, nickname: "Bob", privateKey: .make(.p256V1))
        for index in stored {
            let source = KeychainItems(service: [other.p256Metadata, other.p256PrivateKey][index])
            try allItems[index].add(isReadable ? source.data(id: id) : Data("{}".utf8), id: id)
        }

        try expectRefused(with: .existingIdentityCannotBeReplaced)

        // Also beside a tagged private key, which would otherwise only need its metadata.
        try allItems[3].add(Data(#"{"privateKey":"\#(key.bytes.base64EncodedString())","suite":"mldsa65-v1"}"#.utf8), id: id)
        try expectRefused(with: .existingIdentityCannotBeReplaced)
    }

    @Test func testTheSameIdentityIsAlreadyOnThisDevice() throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Old", privateKey: key)
        try expectRefused(with: .alreadyOnThisDevice)
    }

    /// The file has the same key, so deleting loses nothing.
    @Test func testTheSameIdentityWithoutAUsablePrivateKeyMustBeDeletedFirst() throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Old", privateKey: key)
        let metadata = try allItems[2].data(id: id)
        try allItems[3].replace(Data("{}".utf8), id: id)
        try expectRefused(with: .mustBeDeletedFirst, "unreadable private key")

        try repo.deleteIdentityKey(id: id, isTagged: true)
        try allItems[2].add(metadata, id: id)
        try expectRefused(with: .mustBeDeletedFirst, "metadata alone")

        try repo.deleteIdentityKey(id: id, isTagged: true)
        try importFile()
        try expectUsable()
    }

    /// With or without a usable private key: it may still have to sync.
    @Test func testAnIdentityWithAnotherKeyIsRefusedWithAWarning() throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Old", privateKey: .make(.mldsa65V1))
        try expectRefused(with: .anotherKeyWouldBeLost, "another key")
        try allItems[3].replace(Data("{}".utf8), id: id)
        try expectRefused(with: .anotherKeyWouldBeLost, "unreadable private key")
        // Nobody knows which key it is.
        try allItems[2].replace(Data("{}".utf8), id: id)
        try expectRefused(with: .anotherKeyWouldBeLost, "unreadable metadata")
    }

    @Test func testMissingMetadataIsAddedToTheSamePrivateKey() throws {
        defer { try? repo.deleteAllIdentityKeys() }
        let stored = Data(#"{"privateKey":"\#(key.bytes.base64EncodedString())","suite":"mldsa65-v1","later":1}"#.utf8)
        try allItems[3].add(stored, id: id)

        try importFile()

        try expectUsable()
        #expect(try allItems[3].data(id: id) == stored)
    }

    @Test func testAnotherPrivateKeyAloneIsRefused() throws {
        defer { try? repo.deleteAllIdentityKeys() }
        let other = try PrivateKeyMaterial.make(.mldsa65V1).bytes.base64EncodedString()
        try allItems[3].add(Data("{}".utf8), id: id)

        for stored in [
            "{}", "not json",
            #"{"privateKey":"\#(other)","suite":"mldsa65-v1"}"#,
            #"{"privateKey":"\#(key.bytes.base64EncodedString())","suite":"future-v1"}"#,
        ] {
            try allItems[3].replace(Data(stored.utf8), id: id)
            try expectRefused(with: .anotherPrivateKeyExists, "\(stored)")
        }
    }
}

#endif
