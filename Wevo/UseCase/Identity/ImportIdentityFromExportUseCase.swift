//
//  ImportIdentityFromExportUseCase.swift
//  Wevo
//
//  Created on 3/11/26.
//

import Foundation

enum ImportIdentityFromExportUseCaseError: Error, LocalizedError {
    case invalidPrivateKeyEncoding
    case invalidPrivateKeyFormat
    case identityAlreadyExists
    case existingIdentityCannotBeReplaced
    case legacyPlaintextUnsupported
    case decryptionFailed
    case publicKeyMismatch
    case replacementFailed
    case replacementIncomplete

    var errorDescription: String? {
        switch self {
        case .invalidPrivateKeyEncoding:
            return "Invalid private key encoding."
        case .invalidPrivateKeyFormat:
            return "Invalid private key format. Not a valid P256 key."
        case .identityAlreadyExists:
            return "An identity with this ID already exists on this device."
        case .existingIdentityCannotBeReplaced:
            return "An identity with this ID already exists on this device, and it uses another type of key, so this file cannot replace it. Nothing was changed."
        case .legacyPlaintextUnsupported:
            return "This is an old, unencrypted identity export and can no longer be imported. Please re-export it from an updated version of the app."
        case .decryptionFailed:
            return "Could not decrypt. The passphrase is incorrect or the file is corrupted."
        case .publicKeyMismatch:
            return "The file is inconsistent: the decrypted key does not match its stated public key."
        case .replacementFailed:
            return "Could not replace the identity. The one on this device was not changed. Please try again."
        case .replacementIncomplete:
            return "Could not replace the identity, and the one on this device could not be fully restored. Try importing it again now, before you close this screen."
        }
    }
}

protocol ImportIdentityFromExportUseCase {
    func readFromFile(url: URL) throws -> IdentityEncryptedExport
    func execute(exportData: IdentityEncryptedExport, passphrase: String, overwriteConfirmed: Bool) throws
}

struct ImportIdentityFromExportUseCaseImpl: ImportIdentityFromExportUseCase {
    let keychainRepository: KeychainRepository

    /// Whether the file has a `version` key at all. A key holding `null` still counts: decoding it as
    /// an optional would make it look absent.
    private struct VersionProbe: Decodable {
        let hasVersion: Bool

        private enum CodingKeys: String, CodingKey {
            case version
        }

        init(from decoder: Decoder) throws {
            hasVersion = try decoder.container(keyedBy: CodingKeys.self).contains(.version)
        }
    }

    func execute(exportData: IdentityEncryptedExport, passphrase: String, overwriteConfirmed: Bool) throws {
        // Decode the encrypted envelope's fields.
        guard let salt = Data(base64Encoded: exportData.salt),
              let sealed = Data(base64Encoded: exportData.sealed) else {
            throw ImportIdentityFromExportUseCaseError.invalidPrivateKeyEncoding
        }

        // Decrypt the private key. A wrong passphrase or any tampering fails AES-GCM authentication.
        let privateKeyData: Data
        do {
            privateKeyData = try IdentityExportCrypto.decrypt(
                sealed: sealed, salt: salt, iterations: exportData.iterations, passphrase: passphrase
            )
        } catch {
            throw ImportIdentityFromExportUseCaseError.decryptionFailed
        }

        // Validate as a P256 private key: a version 1 file never holds any other.
        let privateKey = PrivateKeyMaterial(suiteID: .p256V1, bytes: privateKeyData)
        let publicKey: PublicKeyMaterial?
        do {
            publicKey = PublicKeyMaterial(try privateKey.publicKey)
        } catch {
            throw ImportIdentityFromExportUseCaseError.invalidPrivateKeyFormat
        }

        // The decrypted key is GCM-authenticated, but the cleartext publicKey is not. Reject if the
        // key does not match the previewed public key, so a tampered envelope cannot import a key
        // under a mismatched identity/preview. The keys are compared, not their text: an identity can have
        // an older spelling, and keeps it, because proposes and contacts match a key by its text.
        guard PublicKeyMaterial.isP256Key(exportData.publicKey),
              publicKey == PublicKeyMaterial(exportData.publicKey) else {
            throw ImportIdentityFromExportUseCaseError.publicKeyMismatch
        }

        // Only after the import is fully validated: if an identity with this ID already exists,
        // require explicit confirmation before replacing it — importing must never silently
        // overwrite an existing private key, and a malformed/tampered file must never destroy one.
        // A tagged one is never replaced, usable or not: its ID cannot also hold the P-256 key of
        // this file.
        // Only this ID is read, so that another identity's broken metadata does not get in the way.
        // If it cannot be read, `createIdentity` still refuses an ID that is in use.
        let existing = (try? keychainRepository.getIdentities(id: exportData.id)) ?? (p256: nil, tagged: nil)
        // A private key without metadata counts too, for both: sync or an earlier failure can leave one.
        let hasTaggedPrivateKey = (try? keychainRepository.hasPrivateKey(id: exportData.id, isTagged: true)) ?? false
        guard existing.tagged == nil, !hasTaggedPrivateKey else {
            throw ImportIdentityFromExportUseCaseError.existingIdentityCannotBeReplaced
        }
        let hasPrivateKey = (try? keychainRepository.hasPrivateKey(id: exportData.id, isTagged: false)) ?? false
        let isInUse = existing.p256 != nil || hasPrivateKey
        if isInUse, !overwriteConfirmed {
            throw ImportIdentityFromExportUseCaseError.identityAlreadyExists
        }

        guard isInUse else {
            try keychainRepository.createIdentity(
                id: exportData.id,
                nickname: exportData.nickname,
                publicKey: exportData.publicKey,
                privateKey: privateKey
            )
            return
        }
        // The same key keeps the spelling that it has here, which the proposes on this device match.
        let storedSpelling = (existing.p256?.publicKey).flatMap { PublicKeyMaterial($0) == publicKey ? $0 : nil }
        do {
            try keychainRepository.replaceIdentity(
                id: exportData.id,
                nickname: exportData.nickname,
                publicKey: storedSpelling ?? exportData.publicKey,
                privateKey: privateKey
            )
        } catch KeychainError.restoreFailed {
            throw ImportIdentityFromExportUseCaseError.replacementIncomplete
        } catch {
            throw ImportIdentityFromExportUseCaseError.replacementFailed
        }
    }

    func readFromFile(url: URL) throws -> IdentityEncryptedExport {
        let data = try readImportData(from: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // The old plaintext format has no version. Give it a clear message of its own.
        if let probe = try? decoder.decode(VersionProbe.self, from: data), !probe.hasVersion,
           (try? decoder.decode(IdentityPlainExport.self, from: data)) != nil {
            throw ImportIdentityFromExportUseCaseError.legacyPlaintextUnsupported
        }

        let export = try decodeImportData(
            IdentityEncryptedExport.self,
            from: data,
            suites: [.p256V1],
            decoder: decoder
        )
        // Bound the untrusted iteration count: prevents a UInt32 overflow trap (crash) and an
        // abusively slow PBKDF2 (CPU/UI DoS) when deriving the key below.
        guard export.kdf == IdentityEncryptedExport.kdfName,
              (IdentityExportCrypto.minIterations...IdentityExportCrypto.maxIterations).contains(export.iterations) else {
            throw ImportFileError.unreadable
        }
        return export
    }
}
