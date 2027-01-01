//
//  IdentityEncryptedExport.swift
//  Wevo
//

import Foundation

/// Passphrase-encrypted `.wevo-identity` export envelope.
///
/// Metadata (`id`, `nickname`, `publicKey`) is stored in cleartext — none of it is secret, and it
/// lets the import screen show a preview before the passphrase is entered. Only the private key is
/// encrypted, as the bytes that the Keychain holds: 32 raw bytes for P-256 (`version` 1), the 64-byte
/// integrity-checked representation for ML-DSA-65 (`version` 2, Decision 0008). It is sealed with
/// AES-GCM under a key derived from the user's passphrase via PBKDF2-HMAC-SHA256 (see
/// `IdentityExportCrypto`). This replaces the previous plaintext export, which wrote the raw private
/// key to disk with no protection.
struct IdentityEncryptedExport: Codable {
    let version: Int
    let id: UUID
    let nickname: String
    let publicKey: String
    let exportedAt: Date
    let kdf: String
    let iterations: Int
    let salt: String      // base64
    let sealed: String    // base64 of AES-GCM combined box (nonce + ciphertext + tag)

    static let currentVersion = 1
    static let kdfName = "PBKDF2-SHA256"
}
