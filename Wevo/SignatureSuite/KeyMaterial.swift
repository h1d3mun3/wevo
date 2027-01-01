//
//  KeyMaterial.swift
//  Wevo
//

import CryptoKit
import Foundation

/// A public key and the suite it belongs to. Two are equal if they are the same key, however it was
/// spelled.
nonisolated struct PublicKeyMaterial: Equatable {
    let suiteID: SignatureSuiteID
    let rawBytes: Data

    /// Derives the suite from the key string. Nil if no known suite can use the key.
    ///
    /// Never store or sign a string made again from this value: v1 signatures cover the original.
    init?(_ publicKey: String) {
        for id in SignatureSuiteID.allCases {
            if let rawBytes = id.suite.rawPublicKey(from: publicKey) {
                self.suiteID = id
                self.rawBytes = rawBytes
                return
            }
        }
        return nil
    }

    /// The suite of a key that signatures can be verified with, or nil if it is not one. P-256 takes
    /// every spelling that releases accept, and it ignores `kty`, so a key with its coordinates that
    /// calls itself ML-DSA is refused here.
    static func usableSuiteID(of jwk: String) -> SignatureSuiteID? {
        struct Fields: Decodable { let kty: String }
        guard let suiteID = PublicKeyMaterial(jwk)?.suiteID else { return nil }
        let keyType = (try? JSONDecoder().decode(Fields.self, from: Data(jwk.utf8)))?.kty
        return suiteID == .p256V1 && keyType == "AKP" ? nil : suiteID
    }

    /// Whether v1 signatures by this key can be verified.
    static func isP256Key(_ jwk: String) -> Bool {
        usableSuiteID(of: jwk) == .p256V1
    }

    /// First 16 bytes (128 bits) of SHA-256 of the raw key, as colon-separated hex.
    ///
    /// The fingerprint is the out-of-band anchor for verifying a contact's key, so it must be wide
    /// enough that forging a key with a matching one is infeasible. 64 bits was brute-forceable.
    var fingerprint: String {
        SHA256.hash(data: rawBytes).prefix(16)
            .map { String(format: "%02X", $0) }
            .joined(separator: ":")
    }

    /// The fingerprint of a public key string. A string that is not a known key is shown by its first
    /// characters instead.
    static func fingerprintDisplay(for publicKey: String) -> String {
        PublicKeyMaterial(publicKey)?.fingerprint ?? String(publicKey.prefix(16)) + "..."
    }

    /// False or an error if the signature is malformed.
    func isValidSignature(_ signature: Data, for message: Data) throws -> Bool {
        try suiteID.suite.isValidSignature(signature, for: message, rawPublicKey: rawBytes)
    }
}

/// A private key and the suite it belongs to.
///
/// `bytes` is exactly what is stored. It is not checked here, so that an unreadable key can still
/// be reported by the operation that needs it.
nonisolated struct PrivateKeyMaterial: Equatable {
    let suiteID: SignatureSuiteID
    let bytes: Data

    enum UntaggedStorageError: Error, LocalizedError {
        case notP256

        var errorDescription: String? {
            "This key cannot be saved in this format."
        }
    }

    /// The bytes for a place that has no room for the suite and is read as P-256: the existing
    /// Keychain service and version 1 identity files. Always use this to write there, so that a key
    /// of another suite can never be stored as if it were a P-256 key.
    var untaggedP256Bytes: Data {
        get throws {
            guard suiteID == .p256V1 else { throw UntaggedStorageError.notP256 }
            return bytes
        }
    }

    static func make(_ suiteID: SignatureSuiteID) throws -> PrivateKeyMaterial {
        PrivateKeyMaterial(suiteID: suiteID, bytes: try suiteID.suite.makePrivateKey())
    }

    /// The public key, as the string that is stored, sent and signed.
    var publicKey: String {
        get throws { try suiteID.suite.publicKey(ofPrivateKey: bytes) }
    }

    func signature(for message: Data) throws -> Data {
        try suiteID.suite.signature(for: message, privateKey: bytes)
    }
}
