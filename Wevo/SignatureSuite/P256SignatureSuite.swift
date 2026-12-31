//
//  P256SignatureSuite.swift
//  Wevo
//

import CryptoKit
import Foundation

/// `p256-v1`: ECDSA on P-256 with SHA-256.
///
/// Frozen. A private key is its 32 raw bytes, a public key is a JWK, and a signature is DER.
nonisolated struct P256SignatureSuite: SignatureSuite {
    func makePrivateKey() -> Data {
        P256.Signing.PrivateKey().rawRepresentation
    }

    func publicKey(ofPrivateKey privateKey: Data) throws -> String {
        try P256.Signing.PrivateKey(rawRepresentation: privateKey).publicKey.jwkString
    }

    func rawPublicKey(from publicKey: String) -> Data? {
        P256.Signing.PublicKey.fromJWKString(publicKey)?.rawRepresentation
    }

    func signature(for message: Data, privateKey: Data) throws -> Data {
        try P256.Signing.PrivateKey(rawRepresentation: privateKey).signature(for: message).derRepresentation
    }

    func isValidSignature(_ signature: Data, for message: Data, rawPublicKey: Data) throws -> Bool {
        let key = try P256.Signing.PublicKey(rawRepresentation: rawPublicKey)
        return key.isValidSignature(try P256.Signing.ECDSASignature(derRepresentation: signature), for: message)
    }

    /// The raw bytes of a private key in raw or X9.63 form, or nil if it is neither.
    /// Only for `migrateKey`: no other code accepts X9.63.
    static func rawPrivateKey(fromRawOrX963 data: Data) -> Data? {
        if let key = try? P256.Signing.PrivateKey(rawRepresentation: data) {
            return key.rawRepresentation
        }
        return (try? P256.Signing.PrivateKey(x963Representation: data))?.rawRepresentation
    }
}
