//
//  MLDSA65SignatureSuiteTests.swift
//  WevoTests
//

import CryptoKit
import Foundation
import Testing
@testable import Wevo

/// The suite as the app uses it, against the vectors shared with wevo-space.
struct MLDSA65SignatureSuiteTests {
    nonisolated private static let vectors = SignedMessageV2Vectors.shared
    nonisolated private static let jwk = vectors.keys[0].publicKey

    private func privateKey(seed: String) throws -> PrivateKeyMaterial {
        let seed = Data(repeating: try #require(UInt8(seed.prefix(2), radix: 16)), count: 32)
        let key = try MLDSA65.PrivateKey(seedRepresentation: seed, publicKey: nil)
        return PrivateKeyMaterial(suiteID: .mldsa65V1, bytes: key.integrityCheckedRepresentation)
    }

    @Test func testIDIsPermanent() {
        #expect(SignatureSuiteID.mldsa65V1.rawValue == "mldsa65-v1")
    }

    @Test(arguments: vectors.keys.indices)
    func testKeysMatchVectors(index: Int) throws {
        let vector = Self.vectors.keys[index]
        #expect(try privateKey(seed: vector.seed).publicKey == vector.publicKey)
        let material = try #require(PublicKeyMaterial(vector.publicKey))
        #expect(material.suiteID == .mldsa65V1)
        #expect(material.rawBytes.count == 1952)
        #expect(!PublicKeyMaterial.isP256Key(vector.publicKey))
    }

    /// Worked out from the vector file with another program.
    @Test func testFingerprint() {
        #expect(PublicKeyMaterial(Self.jwk)?.fingerprint == "83:EE:80:FC:BC:AF:48:72:ED:02:3E:55:CB:10:D7:A2")
    }

    @Test func testVerifiesVectorSignatures() throws {
        for vector in Self.vectors.proposes {
            let key = try #require(PublicKeyMaterial(vector.creatorPublicKey))
            let signature = try #require(Data(base64Encoded: vector.signature))
            #expect(try key.isValidSignature(signature, for: vector.signedMessage()))
            #expect(try !key.isValidSignature(signature, for: Data("other".utf8)))
        }
    }

    @Test func testSignsWithAKeyItMade() throws {
        let key = try PrivateKeyMaterial.make(.mldsa65V1)
        #expect(key.bytes.count == 64)
        #expect(try key != .make(.mldsa65V1))
        let message = Data("message".utf8)
        let signature = try key.signature(for: message)
        #expect(signature.count == 3309)
        let publicKey = try #require(PublicKeyMaterial(try key.publicKey))
        #expect(publicKey.suiteID == .mldsa65V1)
        #expect(try publicKey.isValidSignature(signature, for: message))

        var changed = signature
        changed[0] ^= 1
        for invalid in [changed, signature.dropLast(), signature + [0], Data()] {
            #expect((try? publicKey.isValidSignature(Data(invalid), for: message)) != true)
        }
    }

    @Test func testRejectsOtherPrivateKeyBytes() throws {
        var damaged = try PrivateKeyMaterial.make(.mldsa65V1).bytes
        damaged[0] ^= 1
        for bytes in [damaged, Data(repeating: 1, count: 32), P256KeyVector.privateKey, Data()] {
            let key = PrivateKeyMaterial(suiteID: .mldsa65V1, bytes: bytes)
            #expect(throws: (any Error).self) { try key.publicKey }
            #expect(throws: (any Error).self) { try key.signature(for: Data()) }
        }
    }

    /// One key must not have two spellings: they would count as two identities.
    @Test(arguments: [
        jwk + " ",
        jwk.replacingOccurrences(of: ",", with: ", "),
        jwk.replacingOccurrences(of: #""alg":"ML-DSA-65","kty":"AKP""#, with: #""kty":"AKP","alg":"ML-DSA-65""#),
        jwk.replacingOccurrences(of: #""alg":"ML-DSA-65","#, with: ""),
        jwk.replacingOccurrences(of: "ML-DSA-65", with: "ML-DSA-87"),
        jwk.replacingOccurrences(of: #""}"#, with: #"="}"#),
        jwk.replacingOccurrences(of: #""}"#, with: #"","priv":""}"#),
    ])
    func testOtherSpellingsHaveNoSuite(publicKey: String) {
        #expect(publicKey != Self.jwk)
        #expect(PublicKeyMaterial(publicKey) == nil)
    }

    // MARK: - Tags

    @Test(arguments: [
        ("a-v1", ["a-v1", "a-v1"], true),
        ("a-v1", ["a-v1", "b-v1"], false),
        ("a-v1", ["b-v1", "b-v1"], false),
        ("a-v1", ["a-v1", nil], false),
        ("a-v1", ["a-v1", "p256-v1"], false),
        ("p256-v1", ["p256-v1", "p256-v1"], false),
    ] as [(String, [String?], Bool)])
    func testTagHasToFitEveryKey(tag: String, keySuites: [String?], isUsable: Bool) {
        #expect(SignatureSuiteID.isUsable(tag: tag, keySuites: keySuites) == isUsable)
    }

    @Test func testSuiteOfATaggedRecord() {
        #expect(SignatureSuiteID(tag: "mldsa65-v1", publicKeys: [Self.jwk]) == .mldsa65V1)
        #expect(SignatureSuiteID(tag: "mldsa65-v1", publicKeys: [Self.jwk, testKey("alice")]) == nil)
        #expect(SignatureSuiteID(tag: "p256-v1", publicKeys: [testKey("alice")]) == nil)
        #expect(SignatureSuiteID(tag: "future-v1", publicKeys: []) == nil)
    }
}
