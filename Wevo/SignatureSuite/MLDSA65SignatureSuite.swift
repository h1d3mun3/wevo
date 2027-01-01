//
//  MLDSA65SignatureSuite.swift
//  Wevo
//

import CryptoKit
import Foundation

/// `mldsa65-v1`: pure ML-DSA-65 with an empty context (Decision 0008).
///
/// Permanent once released. A private key is CryptoKit's integrity-checked representation (64 bytes),
/// a public key is a JWK in its one canonical spelling, and a signature is its 3,309 raw bytes.
nonisolated struct MLDSA65SignatureSuite: SignatureSuite {
    func makePrivateKey() throws -> Data {
        try MLDSA65.PrivateKey().integrityCheckedRepresentation
    }

    func publicKey(ofPrivateKey privateKey: Data) throws -> String {
        Self.jwk(rawPublicKey: try key(privateKey).publicKey.rawRepresentation)
    }

    func rawPublicKey(from publicKey: String) -> Data? {
        struct Fields: Decodable { let pub: String }
        // Writing the key again and comparing bytes rejects every other spelling, including bits
        // set in the unused end of `pub`.
        guard let fields = try? JSONDecoder().decode(Fields.self, from: Data(publicKey.utf8)),
              let raw = Data(base64URLEncoded: fields.pub),
              raw.count == 1952,
              publicKey.utf8.elementsEqual(Self.jwk(rawPublicKey: raw).utf8) else { return nil }
        return raw
    }

    func signature(for message: Data, privateKey: Data) throws -> Data {
        try key(privateKey).signature(for: message)
    }

    func isValidSignature(_ signature: Data, for message: Data, rawPublicKey: Data) throws -> Bool {
        try MLDSA65.PublicKey(rawRepresentation: rawPublicKey).isValidSignature(signature, for: message)
    }

    /// Throws if the bytes are damaged, or are a 32-byte seed.
    private func key(_ privateKey: Data) throws -> MLDSA65.PrivateKey {
        try MLDSA65.PrivateKey(integrityCheckedRepresentation: privateKey)
    }

    private static func jwk(rawPublicKey: Data) -> String {
        #"{"alg":"ML-DSA-65","kty":"AKP","pub":"\#(rawPublicKey.base64URLEncodedString())"}"#
    }
}
