//
//  ImportIdentityFromExportUseCaseTests.swift
//  WevoTests
//

import Testing
import Foundation
import CryptoKit
@testable import Wevo

struct ImportIdentityFromExportUseCaseTests {

    let mockKeychainRepository = MockKeychainRepository()

    /// Builds a valid encrypted export for a P256 key sealed with `passphrase`.
    static func makeEncryptedExport(
        id: UUID = UUID(),
        nickname: String = "Test Key",
        passphrase: String,
        privateKey: Data? = nil,
        publicKey: String? = nil
    ) throws -> (export: IdentityEncryptedExport, privateKey: Data) {
        let priv = privateKey ?? P256.Signing.PrivateKey().rawRepresentation
        let (salt, sealed) = try IdentityExportCrypto.encrypt(priv, passphrase: passphrase)
        // Derive the matching JWK public key when the material is a valid P256 key (import now
        // verifies the decrypted key against this field); fall back for deliberately-invalid keys.
        let pubJWK = publicKey ?? (try? P256.Signing.PrivateKey(rawRepresentation: priv).publicKey.jwkString) ?? "PK"
        let export = IdentityEncryptedExport(
            version: IdentityEncryptedExport.currentVersion,
            id: id,
            nickname: nickname,
            publicKey: pubJWK,
            exportedAt: .now,
            kdf: IdentityEncryptedExport.kdfName,
            iterations: IdentityExportCrypto.iterations,
            salt: salt.base64EncodedString(),
            sealed: sealed.base64EncodedString()
        )
        return (export, priv)
    }

    @Test("Imports successfully with the correct passphrase")
    func executeSuccess() throws {
        let (export, priv) = try Self.makeEncryptedExport(passphrase: "pass1234abcd")

        try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
            .execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: false)

        #expect(mockKeychainRepository.createIdentityCalled)
        #expect(mockKeychainRepository.createdIdentityID == export.id)
        #expect(mockKeychainRepository.createdNickname == export.nickname)
        #expect(mockKeychainRepository.createdPrivateKey == PrivateKeyMaterial(suiteID: .p256V1, bytes: priv))
    }

    @Test("Wrong passphrase fails with decryptionFailed and does not import")
    func executeFailsWithWrongPassphrase() throws {
        let (export, _) = try Self.makeEncryptedExport(passphrase: "correct-pass")

        #expect(throws: ImportIdentityFromExportUseCaseError.decryptionFailed) {
            try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
                .execute(exportData: export, passphrase: "wrong-pass", overwriteConfirmed: false)
        }
        #expect(!mockKeychainRepository.createIdentityCalled)
    }

    @Test("Tampered ciphertext fails AES-GCM authentication")
    func executeFailsWhenTampered() throws {
        let (original, _) = try Self.makeEncryptedExport(passphrase: "pass1234abcd")
        var sealed = Data(base64Encoded: original.sealed)!
        sealed[sealed.count - 1] ^= 0xFF  // flip a byte of the tag/ciphertext
        let tampered = IdentityEncryptedExport(
            version: original.version, id: original.id, nickname: original.nickname,
            publicKey: original.publicKey, exportedAt: original.exportedAt, kdf: original.kdf,
            iterations: original.iterations, salt: original.salt, sealed: sealed.base64EncodedString()
        )

        #expect(throws: ImportIdentityFromExportUseCaseError.decryptionFailed) {
            try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
                .execute(exportData: tampered, passphrase: "pass1234abcd", overwriteConfirmed: false)
        }
    }

    @Test("Decrypts but rejects non-P256 key material")
    func executeFailsWithInvalidP256Key() throws {
        // 16 bytes decrypt fine but are not a valid 32-byte P256 raw key.
        let (export, _) = try Self.makeEncryptedExport(passphrase: "pass1234abcd", privateKey: Data(repeating: 0x01, count: 16))

        #expect(throws: ImportIdentityFromExportUseCaseError.invalidPrivateKeyFormat) {
            try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
                .execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: false)
        }
    }

    @Test("Replaces an existing Identity only when overwrite is confirmed")
    func executeOverwritesExistingWhenConfirmed() throws {
        let id = UUID()
        mockKeychainRepository.getAllIdentitiesResult = [Identity(id: id, nickname: "Old Key", publicKey: "OldPublicKey")]
        let (export, _) = try Self.makeEncryptedExport(id: id, nickname: "New Key", passphrase: "pass1234abcd")

        try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
            .execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: true)

        #expect(mockKeychainRepository.replacedIdentityID == id)
        #expect(mockKeychainRepository.replacedNickname == "New Key")
        #expect(!mockKeychainRepository.deleteIdentityKeyCalled)
        #expect(!mockKeychainRepository.createIdentityCalled)
    }

    @Test("A failed replacement tells the user what state the identity is in", arguments: [false, true])
    func executeReportsAFailedReplacement(restoreFailed: Bool) throws {
        let id = UUID()
        mockKeychainRepository.getAllIdentitiesResult = [Identity(id: id, nickname: "Old Key", publicKey: "OldPublicKey")]
        mockKeychainRepository.replaceIdentityError = restoreFailed
            ? KeychainError.restoreFailed : KeychainError.unhandledError(status: errSecNotAvailable)
        let (export, _) = try Self.makeEncryptedExport(id: id, passphrase: "pass1234abcd")

        let expected: ImportIdentityFromExportUseCaseError = restoreFailed ? .replacementIncomplete : .replacementFailed
        #expect(throws: expected) {
            try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
                .execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: true)
        }
    }

    @Test("A private key without metadata is only overwritten when confirmed")
    func executeAsksBeforeOverwritingALonePrivateKey() throws {
        mockKeychainRepository.hasUntaggedPrivateKeyResult = true
        let (export, _) = try Self.makeEncryptedExport(passphrase: "pass1234abcd")
        let useCase = ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)

        #expect(throws: ImportIdentityFromExportUseCaseError.identityAlreadyExists) {
            try useCase.execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: false)
        }
        #expect(mockKeychainRepository.replacedIdentityID == nil)

        try useCase.execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: true)
        #expect(mockKeychainRepository.replacedIdentityID == export.id)
        #expect(!mockKeychainRepository.createIdentityCalled)
    }

    @Test("Throws identityAlreadyExists (and does not overwrite) when one exists and overwrite is not confirmed")
    func executeThrowsWhenExistsWithoutConfirmation() throws {
        let id = UUID()
        mockKeychainRepository.getAllIdentitiesResult = [Identity(id: id, nickname: "Old Key", publicKey: "OldPublicKey")]
        let (export, _) = try Self.makeEncryptedExport(id: id, nickname: "New Key", passphrase: "pass1234abcd")

        let useCase = ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
        #expect(throws: ImportIdentityFromExportUseCaseError.identityAlreadyExists) {
            try useCase.execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: false)
        }
        // The existing identity must remain untouched when overwrite is not confirmed.
        #expect(!mockKeychainRepository.deleteIdentityKeyCalled)
        #expect(!mockKeychainRepository.createIdentityCalled)
        #expect(mockKeychainRepository.replacedIdentityID == nil)
    }

    /// The file holds a P-256 key, which cannot be stored under an ID that a tagged identity has, so
    /// no replacement is possible.
    @Test("An identity of another suite is never replaced", arguments: [false, true], [false, true])
    func executeRefusesToReplaceATaggedIdentity(isReadOnly: Bool, alsoP256: Bool) throws {
        let id = UUID()
        let tagged = Identity(id: id, nickname: "Other", publicKey: "other key", isReadOnly: isReadOnly, isTagged: true)
        let p256 = Identity(id: id, nickname: "Old Key", publicKey: "OldPublicKey")
        mockKeychainRepository.getAllIdentitiesResult = (alsoP256 ? [p256] : []) + [tagged]
        let (export, _) = try Self.makeEncryptedExport(id: id, passphrase: "pass1234abcd")

        for confirmed in [false, true] {
            #expect(throws: ImportIdentityFromExportUseCaseError.existingIdentityCannotBeReplaced) {
                try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
                    .execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: confirmed)
            }
        }
        #expect(mockKeychainRepository.replacedIdentityID == nil)
        #expect(!mockKeychainRepository.createIdentityCalled)
    }

    #if targetEnvironment(simulator)
    @Test("Metadata of another identity that cannot be decoded does not stop a replacement")
    func executeReplacesBesideUndecodableMetadata() throws {
        let services = KeychainServices(prefix: "WevoTests.\(UUID().uuidString)")
        let repo = KeychainRepositoryImpl(services: services)
        defer { try? repo.deleteAllIdentityKeys() }
        let (export, priv) = try Self.makeEncryptedExport(nickname: "New Key", passphrase: "pass1234abcd")
        try repo.createIdentity(id: export.id, nickname: "Old Key", privateKey: .make(.p256V1))
        try KeychainItems(service: services.p256Metadata).add(Data("{}".utf8), id: UUID())

        try ImportIdentityFromExportUseCaseImpl(keychainRepository: repo)
            .execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: true)

        #expect(try repo.getIdentity(id: export.id).nickname == "New Key")
        #expect(try repo.getPrivateKey(id: export.id, isTagged: false).bytes == priv)
    }
    #endif

    @Test("readFromFile rejects the legacy plaintext format (B案)")
    func readFromFileRejectsLegacy() throws {
        let legacy = IdentityPlainExport(id: UUID(), nickname: "Old", publicKey: "PK", privateKey: "AAAA", exportedAt: .now)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("legacy-\(UUID()).wevo-identity")
        try encoder.encode(legacy).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(throws: ImportIdentityFromExportUseCaseError.legacyPlaintextUnsupported) {
            _ = try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository).readFromFile(url: url)
        }
    }

    @Test("readFromFile accepts a valid encrypted envelope")
    func readFromFileAcceptsEncrypted() throws {
        let (export, _) = try Self.makeEncryptedExport(passphrase: "pass1234abcd")
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("enc-\(UUID()).wevo-identity")
        try encoder.encode(export).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let read = try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository).readFromFile(url: url)
        #expect(read.id == export.id)
        #expect(read.version == IdentityEncryptedExport.currentVersion)
    }

    @Test("Rejects when the decrypted key does not match the stated publicKey")
    func executeRejectsPublicKeyMismatch() throws {
        let (valid, _) = try Self.makeEncryptedExport(passphrase: "pass1234abcd")
        // Same ciphertext/salt/passphrase, but a wrong cleartext publicKey.
        let tampered = IdentityEncryptedExport(
            version: valid.version, id: valid.id, nickname: valid.nickname,
            publicKey: "WRONG-PUBLIC-KEY", exportedAt: valid.exportedAt, kdf: valid.kdf,
            iterations: valid.iterations, salt: valid.salt, sealed: valid.sealed
        )

        #expect(throws: ImportIdentityFromExportUseCaseError.publicKeyMismatch) {
            try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
                .execute(exportData: tampered, passphrase: "pass1234abcd", overwriteConfirmed: false)
        }
        #expect(!mockKeychainRepository.createIdentityCalled)
    }

    /// Proposes and contacts match a key by its text, so the identity has to keep the one it had.
    @Test("Accepts every spelling of the public key and stores the one in the file",
          arguments: [P256KeyVector.jwk] + P256KeyVector.otherVerifiableSpellings)
    func executeKeepsTheSpellingOfThePublicKey(publicKey: String) throws {
        let (export, _) = try Self.makeEncryptedExport(
            passphrase: "pass1234abcd", privateKey: P256KeyVector.privateKey, publicKey: publicKey
        )
        let useCase = ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)

        try useCase.execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: false)
        #expect(mockKeychainRepository.createdPublicKey == publicKey)

        mockKeychainRepository.getAllIdentitiesResult = [Identity(id: export.id, nickname: "Old Key", publicKey: "OldPublicKey")]
        try useCase.execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: true)
        #expect(mockKeychainRepository.replacedPublicKey == publicKey)
    }

    /// Releases store today's spelling when they import, so a file from another device can have that one.
    @Test("Replacing an identity by one with the same key keeps the stored spelling")
    func executeKeepsTheStoredSpellingOfTheSameKey() throws {
        let (export, _) = try Self.makeEncryptedExport(
            nickname: "New Key", passphrase: "pass1234abcd", privateKey: P256KeyVector.privateKey, publicKey: P256KeyVector.jwk
        )
        for stored in P256KeyVector.otherVerifiableSpellings {
            mockKeychainRepository.getAllIdentitiesResult = [Identity(id: export.id, nickname: "Old Key", publicKey: stored)]
            try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
                .execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: true)
            #expect(mockKeychainRepository.replacedPublicKey == stored)
            #expect(mockKeychainRepository.replacedNickname == "New Key")
        }
    }

    @Test("Rejects the public key of another identity, and one that nobody can verify with", arguments: [
        P256KeyVector.otherJWK,
        P256KeyVector.rawBase64,
        P256KeyVector.jwk.replacingOccurrences(of: #""EC""#, with: #""AKP""#),
    ])
    func executeRejectsAnotherPublicKey(publicKey: String) throws {
        let (export, _) = try Self.makeEncryptedExport(
            passphrase: "pass1234abcd", privateKey: P256KeyVector.privateKey, publicKey: publicKey
        )
        #expect(throws: ImportIdentityFromExportUseCaseError.publicKeyMismatch) {
            try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
                .execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: false)
        }
        #expect(!mockKeychainRepository.createIdentityCalled)
    }

    #if targetEnvironment(simulator)
    @Test("An identity with an older spelling can be exported, imported, and used as before", arguments: [false, true])
    func anOlderSpellingSurvivesExportAndImport(replacing: Bool) throws {
        let repo = KeychainRepositoryImpl(services: KeychainServices(prefix: "WevoTests.\(UUID().uuidString)"))
        defer { try? repo.deleteAllIdentityKeys() }
        let id = UUID(), publicKey = P256KeyVector.otherVerifiableSpellings[0]
        let key = PrivateKeyMaterial(suiteID: .p256V1, bytes: P256KeyVector.privateKey)
        try repo.createIdentity(id: id, nickname: "Alice", publicKey: publicKey, privateKey: key)
        let url = try ExportIdentityUseCaseImpl(keychainRepository: repo)
            .execute(identity: repo.getIdentity(id: id), passphrase: "pass1234abcd")
        defer { try? FileManager.default.removeItem(at: url) }
        try repo.deleteAllIdentityKeys()
        if replacing { try repo.createIdentity(id: id, nickname: "Old Key", privateKey: .make(.p256V1)) }

        let useCase = ImportIdentityFromExportUseCaseImpl(keychainRepository: repo)
        try useCase.execute(
            exportData: useCase.readFromFile(url: url), passphrase: "pass1234abcd", overwriteConfirmed: replacing
        )

        let identity = try repo.getIdentity(id: id)
        #expect(identity.publicKey == publicKey)
        #expect(identity.nickname == "Alice")
        #expect(throws: Never.self) { try repo.signMessage(Data("message".utf8), as: identity) }
    }

    @Test("The Keychain never stores the public key of another identity")
    func keychainRefusesAPublicKeyThatDoesNotBelongToThePrivateKey() throws {
        let repo = KeychainRepositoryImpl(services: KeychainServices(prefix: "WevoTests.\(UUID().uuidString)"))
        defer { try? repo.deleteAllIdentityKeys() }
        for publicKey in [testKey("other"), SignedMessageV2Vectors.shared.keys[0].publicKey, "any text"] {
            #expect(throws: KeychainError.invalidData) {
                try repo.createIdentity(id: UUID(), nickname: "Alice", publicKey: publicKey, privateKey: .make(.p256V1))
            }
            #expect(throws: KeychainError.invalidData) {
                try repo.replaceIdentity(id: UUID(), nickname: "Alice", publicKey: publicKey, privateKey: .make(.p256V1))
            }
        }
        #expect(try repo.getAllIdentities().isEmpty)
    }
    #endif

    @Test("readFromFile rejects an out-of-range iteration count (crash / PBKDF2 DoS guard)")
    func readFromFileRejectsBadIterations() throws {
        let (valid, _) = try Self.makeEncryptedExport(passphrase: "pass1234abcd")
        // 5e9 exceeds UInt32.max (would trap in deriveKey) and the accepted range.
        let bad = IdentityEncryptedExport(
            version: valid.version, id: valid.id, nickname: valid.nickname,
            publicKey: valid.publicKey, exportedAt: valid.exportedAt, kdf: valid.kdf,
            iterations: 5_000_000_000, salt: valid.salt, sealed: valid.sealed
        )
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("baditer-\(UUID()).wevo-identity")
        try encoder.encode(bad).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(throws: ImportFileError.unreadable) {
            _ = try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository).readFromFile(url: url)
        }
    }

    private func readJSON(_ json: String) throws -> IdentityEncryptedExport {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("raw-\(UUID()).wevo-identity")
        try Data(json.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository).readFromFile(url: url)
    }

    @Test("readFromFile asks to update for a newer version, even if the rest cannot be decoded", arguments: [
        #"{"version": 3}"#,
        #"{"version": 3, "keys": [], "kdf": "new-kdf"}"#,
        // Carries every legacy field, but declares a newer version.
        #"{"version": 3, "id": "00000000-0000-0000-0000-000000000000", "nickname": "n", "publicKey": "p", "privateKey": "k", "exportedAt": "2026-01-01T00:00:00Z"}"#
    ])
    func readFromFileAsksToUpdate(json: String) {
        #expect(throws: ImportFileError.newerVersion) {
            _ = try readJSON(json)
        }
    }

    @Test("readFromFile reports a broken or lower-version file as unreadable", arguments: [
        "not json",
        "{}",
        #"{"version": 0}"#,
        #"{"version": 1}"#,
        #"{"version": 2}"#,
        #"{"version": 0, "id": "00000000-0000-0000-0000-000000000000", "nickname": "n", "publicKey": "p", "privateKey": "k", "exportedAt": "2026-01-01T00:00:00Z"}"#,
        // Legacy fields plus a version key: not the old format, which has none.
        #"{"version": null, "id": "00000000-0000-0000-0000-000000000000", "nickname": "n", "publicKey": "p", "privateKey": "k", "exportedAt": "2026-01-01T00:00:00Z"}"#,
        #"{"version": "bad", "id": "00000000-0000-0000-0000-000000000000", "nickname": "n", "publicKey": "p", "privateKey": "k", "exportedAt": "2026-01-01T00:00:00Z"}"#
    ])
    func readFromFileRejectsBrokenFile(json: String) {
        #expect(throws: ImportFileError.unreadable) {
            _ = try readJSON(json)
        }
    }

    @Test("readFromFile reports an unknown kdf at the supported version as unreadable")
    func readFromFileRejectsUnknownKDF() throws {
        let (valid, _) = try Self.makeEncryptedExport(passphrase: "pass1234abcd")
        let unknown = IdentityEncryptedExport(
            version: valid.version, id: valid.id, nickname: valid.nickname,
            publicKey: valid.publicKey, exportedAt: valid.exportedAt, kdf: "unknown-kdf",
            iterations: valid.iterations, salt: valid.salt, sealed: valid.sealed
        )
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let json = String(decoding: try encoder.encode(unknown), as: UTF8.self)

        #expect(throws: ImportFileError.unreadable) {
            _ = try readJSON(json)
        }
    }
}
