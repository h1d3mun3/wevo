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
    /// The same key, and it can be used. Like the next two, for a suite other than P-256: such an
    /// identity is never replaced.
    case alreadyOnThisDevice
    /// The same public key, but without a usable private key. Deleting loses nothing that the file
    /// does not have.
    case mustBeDeletedFirst
    /// Another key, or one that cannot be read.
    case anotherKeyWouldBeLost
    /// A private key without an identity is under this ID, and it is not the one in the file.
    case anotherPrivateKeyExists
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
            return "Invalid private key format."
        case .identityAlreadyExists:
            return "An identity with this ID already exists on this device."
        case .existingIdentityCannotBeReplaced:
            return "An identity with this ID already exists on this device, and it uses another type of key, so this file cannot replace it. Nothing was changed."
        case .alreadyOnThisDevice:
            return "This identity is already on this device, with the same key. Nothing was changed."
        case .mustBeDeletedFirst:
            return "This identity is already on this device, but its private key is missing or cannot be used. Delete it first, then import this file again."
        case .anotherKeyWouldBeLost:
            return "An identity with this ID is already on this device, and its key does not match the one in this file. Nothing was changed. If you delete it to import this file, you lose its present key and can no longer sign with it."
        case .anotherPrivateKeyExists:
            return "Another private key with this ID is already on this device, so this file cannot be imported. Nothing was changed."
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
        let suiteID = try requireFittingVersion(exportData)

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

        // Validate as a private key of the suite that the version stands for.
        let privateKey = PrivateKeyMaterial(suiteID: suiteID, bytes: privateKeyData)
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
        guard PublicKeyMaterial.usableSuiteID(of: exportData.publicKey) == suiteID,
              publicKey == PublicKeyMaterial(exportData.publicKey) else {
            throw ImportIdentityFromExportUseCaseError.publicKeyMismatch
        }

        guard suiteID == .p256V1 else {
            try addTaggedIdentity(exportData, privateKey: privateKey)
            return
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

    /// Adds an identity of a suite other than P-256. It never replaces anything: neither a P-256
    /// identity, because one ID must not name both, nor another tagged one.
    private func addTaggedIdentity(_ exportData: IdentityEncryptedExport, privateKey: PrivateKeyMaterial) throws {
        let id = exportData.id
        // If this cannot be read, the repository still refuses an ID that is in use.
        if let reason = try? reasonNotToAdd(exportData) { throw reason }
        do {
            if try keychainRepository.hasPrivateKey(id: id, isTagged: true) {
                try keychainRepository.addMissingTaggedMetadata(id: id, nickname: exportData.nickname, privateKey: privateKey)
            } else {
                try keychainRepository.createIdentity(
                    id: id, nickname: exportData.nickname, publicKey: exportData.publicKey, privateKey: privateKey
                )
            }
        } catch KeychainError.anotherPrivateKey {
            throw ImportIdentityFromExportUseCaseError.anotherPrivateKeyExists
        } catch KeychainError.duplicateItem {
            throw reasonForDuplicate(exportData)
        }
    }

    /// The identity under the ID of a file that is not P-256, as the reason to refuse the file. Nil if
    /// there is none.
    private func reasonNotToAdd(_ exportData: IdentityEncryptedExport) throws -> ImportIdentityFromExportUseCaseError? {
        let id = exportData.id
        guard try !keychainRepository.hasPrivateKey(id: id, isTagged: false) else { return .existingIdentityCannotBeReplaced }
        let existing = try keychainRepository.getIdentities(id: id)
        guard existing.p256 == nil else { return .existingIdentityCannotBeReplaced }
        guard let tagged = existing.tagged else { return nil }
        guard let key = PublicKeyMaterial(tagged.publicKey), key == PublicKeyMaterial(exportData.publicKey) else {
            return .anotherKeyWouldBeLost
        }
        let isUsable = (try? keychainRepository.getPrivateKey(id: id, isTagged: true)) != nil
        return isUsable ? .alreadyOnThisDevice : .mustBeDeletedFirst
    }

    /// For an ID that turned out to be in use only when writing: sync has added something since, or
    /// reading failed.
    private func reasonForDuplicate(_ exportData: IdentityEncryptedExport) -> ImportIdentityFromExportUseCaseError {
        do {
            return try reasonNotToAdd(exportData) ?? .anotherPrivateKeyExists
        } catch {
            // Metadata that cannot be read is a P-256 identity's: a tagged one is listed even then.
            return .existingIdentityCannotBeReplaced
        }
    }

    /// Returns the suite that the version stands for (Decision 0008), and throws if the public key is
    /// of another. Text that is no key is refused when it is compared with the private key.
    @discardableResult
    private func requireFittingVersion(_ export: IdentityEncryptedExport) throws -> SignatureSuiteID {
        let keySuiteID = PublicKeyMaterial(export.publicKey)?.suiteID
        guard let suiteID = SignatureSuiteID(fileVersion: export.version), keySuiteID == nil || keySuiteID == suiteID else {
            throw ImportFileError.unreadable
        }
        return suiteID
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
            decoder: decoder
        )
        // Bound the untrusted iteration count: prevents a UInt32 overflow trap (crash) and an
        // abusively slow PBKDF2 (CPU/UI DoS) when deriving the key below.
        guard export.kdf == IdentityEncryptedExport.kdfName,
              (IdentityExportCrypto.minIterations...IdentityExportCrypto.maxIterations).contains(export.iterations) else {
            throw ImportFileError.unreadable
        }
        try requireFittingVersion(export)
        return export
    }
}
