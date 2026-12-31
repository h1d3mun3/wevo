//
//  P256PublicKeyFormTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// How each form of a P-256 public key found in released data behaves. Verifying needs no stored
/// key, so nothing here touches the Keychain.
struct P256PublicKeyFormTests {
    /// The strings that no release can verify with, although a contact may hold them: the
    /// "Public Key" field of a contact takes any text.
    nonisolated private static let unverifiable = [
        P256KeyVector.rawBase64,
        P256KeyVector.x963Base64,
        P256KeyVector.fingerprint,
        #"{"crv":"P-256","kty":"EC","x":"AAAA","y":"AAAA"}"#,
        #"{"crv":"P-256","kty":"EC","x":"UVkLelFRQNLXhMhWCGaP3--Mgv0fW-UkIVVKDcPQM-0"}"#,
        P256KeyVector.jwk + "extra",
        "",
    ]

    private func verify(publicKey: String, message: String = P256KeyVector.message) throws -> Bool {
        try KeychainRepositoryImpl().verifySignature(
            P256KeyVector.signature, for: message, withPublicKeyString: publicKey
        )
    }

    private func identity(_ publicKey: String) -> Identity {
        Identity(id: UUID(), nickname: "Alice", publicKey: publicKey)
    }

    private func contact(_ publicKey: String) -> Contact {
        Contact(id: UUID(), nickname: "Alice", publicKey: publicKey, createdAt: .now)
    }

    @Test(arguments: [P256KeyVector.jwk] + P256KeyVector.otherVerifiableSpellings)
    func testVerifiesWithEverySpelling(publicKey: String) throws {
        #expect(try verify(publicKey: publicKey))
        #expect(try !verify(publicKey: publicKey, message: "other"))
    }

    @Test(arguments: unverifiable)
    func testOtherStringsCannotVerify(publicKey: String) {
        #expect(throws: KeychainError.invalidData) { try verify(publicKey: publicKey) }
    }

    @Test(arguments: [P256KeyVector.jwk] + P256KeyVector.otherVerifiableSpellings)
    func testFingerprintDoesNotDependOnSpelling(publicKey: String) {
        #expect(GetFingerprintUseCaseImpl().execute(jwkPublicKey: publicKey) == P256KeyVector.fingerprint)
        #expect(identity(publicKey).fingerprintDisplay == P256KeyVector.fingerprint)
        #expect(contact(publicKey).fingerprintDisplay == P256KeyVector.fingerprint)
        #expect(identity(publicKey).publicKeyBase64 == P256KeyVector.rawBase64)
        #expect(contact(publicKey).publicKeyBase64 == P256KeyVector.rawBase64)
    }

    @Test(arguments: unverifiable)
    func testOtherStringsShowTheirBeginningAsFingerprint(publicKey: String) {
        let beginning = String(publicKey.prefix(16)) + "..."
        #expect(GetFingerprintUseCaseImpl().execute(jwkPublicKey: publicKey) == beginning)
        #expect(identity(publicKey).fingerprintDisplay == beginning)
        #expect(contact(publicKey).fingerprintDisplay == beginning)
        #expect(identity(publicKey).publicKeyBase64 == nil)
        #expect(contact(publicKey).publicKeyBase64 == nil)
    }
}
