//
//  ExportIdentityUseCaseTests.swift
//  WevoTests
//

import Testing
import Foundation
import CryptoKit
@testable import Wevo

struct ExportIdentityUseCaseTests {

    let mockKeychainRepository = MockKeychainRepository()

    /// The identity that `key` belongs to, whose private key is then the one in the Keychain.
    private func identity(with key: PrivateKeyMaterial) throws -> Identity {
        mockKeychainRepository.getPrivateKeyResult = key
        return Identity(
            id: UUID(), nickname: "Test Key", publicKey: try key.publicKey, isTagged: key.suiteID != .p256V1
        )
    }

    @Test("Exports an encrypted envelope that does NOT contain the plaintext private key")
    func executeProducesEncryptedFile() throws {
        let privateKeyData = P256.Signing.PrivateKey().rawRepresentation
        let identity = try identity(with: PrivateKeyMaterial(suiteID: .p256V1, bytes: privateKeyData))

        let useCase = ExportIdentityUseCaseImpl(keychainRepository: mockKeychainRepository)
        let url = try useCase.execute(identity: identity, passphrase: "correct-horse-battery")
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(url.pathExtension == "wevo-identity")
        #expect(FileManager.default.fileExists(atPath: url.path))

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decoder.decode(IdentityEncryptedExport.self, from: data)
        #expect(export.version == 1)
        #expect(export.id == identity.id)
        #expect(export.publicKey == identity.publicKey)

        // The plaintext private key must not appear anywhere in the file.
        let content = String(data: data, encoding: .utf8)!
        #expect(!content.contains(privateKeyData.base64EncodedString()))
    }

    @Test("Round-trips: export then decrypt recovers the same private key")
    func exportRoundTrips() throws {
        let privateKeyData = P256.Signing.PrivateKey().rawRepresentation
        let identity = try identity(with: PrivateKeyMaterial(suiteID: .p256V1, bytes: privateKeyData))

        let url = try ExportIdentityUseCaseImpl(keychainRepository: mockKeychainRepository)
            .execute(identity: identity, passphrase: "s3cr3t-passphrase")
        defer { try? FileManager.default.removeItem(at: url) }

        let export = try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
            .readFromFile(url: url)
        let salt = Data(base64Encoded: export.salt)!
        let sealed = Data(base64Encoded: export.sealed)!
        let recovered = try IdentityExportCrypto.decrypt(
            sealed: sealed, salt: salt, iterations: export.iterations, passphrase: "s3cr3t-passphrase"
        )
        #expect(recovered == privateKeyData)
    }

    @Test("Rejects a passphrase shorter than the minimum length")
    func executeRejectsShortPassphrase() throws {
        let identity = try identity(with: .make(.p256V1))
        let useCase = ExportIdentityUseCaseImpl(keychainRepository: mockKeychainRepository)

        // 11 chars — one below the 12-char minimum.
        #expect(throws: IdentityExportCrypto.CryptoError.passphraseTooShort) {
            _ = try useCase.execute(identity: identity, passphrase: "elevenchars")
        }
    }

    /// The names and the encrypted bytes are permanent, and version 1 files are read by every release.
    @Test("The version stands for the kind of key", arguments: [(SignatureSuiteID.p256V1, 1, 32), (.mldsa65V1, 2, 64)])
    func executeWritesTheVersionOfTheSuite(suiteID: SignatureSuiteID, version: Int, keyLength: Int) throws {
        let key = try PrivateKeyMaterial.make(suiteID)
        let identity = try identity(with: key)

        let url = try ExportIdentityUseCaseImpl(keychainRepository: mockKeychainRepository)
            .execute(identity: identity, passphrase: "correct-horse-battery")
        defer { try? FileManager.default.removeItem(at: url) }

        let file = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(Set(file.keys) == [
            "version", "id", "nickname", "publicKey", "exportedAt", "kdf", "iterations", "salt", "sealed",
        ])
        #expect(file["version"] as? Int == version)
        #expect(file["publicKey"] as? String == identity.publicKey)
        #expect(file["kdf"] as? String == "PBKDF2-SHA256")
        let sealed = try #require(file["sealed"] as? String), salt = try #require(file["salt"] as? String)
        let decrypted = try IdentityExportCrypto.decrypt(
            sealed: #require(Data(base64Encoded: sealed)), salt: #require(Data(base64Encoded: salt)),
            iterations: #require(file["iterations"] as? Int), passphrase: "correct-horse-battery"
        )
        #expect(decrypted == key.bytes)
        #expect(decrypted.count == keyLength)
    }

    /// The metadata and the private key sync on their own.
    @Test("Refuses a private key that does not belong to the identity")
    func executeRefusesTheKeyOfAnother() throws {
        let identity = try identity(with: .make(.p256V1))
        mockKeychainRepository.getPrivateKeyResult = try .make(.p256V1)

        #expect(throws: ExportIdentityUseCaseError.privateKeyMismatch) {
            _ = try ExportIdentityUseCaseImpl(keychainRepository: mockKeychainRepository)
                .execute(identity: identity, passphrase: "correct-horse-battery")
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("identity-\(identity.id.uuidString).wevo-identity")
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    /// The keys are compared, not their text: the identity keeps the spelling that it has.
    @Test("Accepts every spelling of the public key", arguments: [P256KeyVector.jwk] + P256KeyVector.otherVerifiableSpellings)
    func executeAcceptsEverySpelling(publicKey: String) throws {
        mockKeychainRepository.getPrivateKeyResult = PrivateKeyMaterial(suiteID: .p256V1, bytes: P256KeyVector.privateKey)
        let identity = Identity(id: UUID(), nickname: "Test Key", publicKey: publicKey)

        let url = try ExportIdentityUseCaseImpl(keychainRepository: mockKeychainRepository)
            .execute(identity: identity, passphrase: "correct-horse-battery")
        defer { try? FileManager.default.removeItem(at: url) }

        let export = try ImportIdentityFromExportUseCaseImpl(keychainRepository: mockKeychainRepository)
            .readFromFile(url: url)
        #expect(export.publicKey == publicKey)
    }

    @Test("Returns error when private key retrieval fails")
    func executeFailsWhenPrivateKeyNotFound() {
        mockKeychainRepository.getPrivateKeyError = KeychainError.itemNotFound
        let identity = Identity(id: UUID(), nickname: "Test Key", publicKey: testKey("me"))

        let useCase = ExportIdentityUseCaseImpl(keychainRepository: mockKeychainRepository)

        #expect(throws: KeychainError.self) {
            _ = try useCase.execute(identity: identity, passphrase: "whatever")
        }
    }
}
