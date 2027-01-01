//
//  P256SignatureSuiteTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

struct P256SignatureSuiteTests {
    private let key = PrivateKeyMaterial(suiteID: .p256V1, bytes: P256KeyVector.privateKey)
    private let message = Data(P256KeyVector.message.utf8)

    @Test func testIDIsPermanent() {
        #expect(SignatureSuiteID.p256V1.rawValue == "p256-v1")
    }

    @Test func testDerivesPublicKeyInTheReleasedSpelling() throws {
        #expect(try key.publicKey == P256KeyVector.jwk)
    }

    @Test(arguments: [P256KeyVector.jwk] + P256KeyVector.otherVerifiableSpellings)
    func testDerivesSuiteFromPublicKey(publicKey: String) throws {
        let material = try #require(PublicKeyMaterial(publicKey))
        #expect(material.suiteID == .p256V1)
        #expect(material.rawBytes.base64EncodedString() == P256KeyVector.rawBase64)
        #expect(material.fingerprint == P256KeyVector.fingerprint)
    }

    @Test(arguments: [
        SignedMessageV2Vectors.shared.keys[0].publicKey, P256KeyVector.rawBase64, P256KeyVector.x963Base64, "",
    ])
    func testOtherKeysHaveNoSuite(publicKey: String) {
        #expect(PublicKeyMaterial(publicKey) == nil)
    }

    @Test func testVerifiesSignatureMadeElsewhere() throws {
        let publicKey = try #require(PublicKeyMaterial(P256KeyVector.jwk))
        let signature = try #require(Data(base64Encoded: P256KeyVector.signature))
        #expect(try publicKey.isValidSignature(signature, for: message))
        #expect(try !publicKey.isValidSignature(signature, for: Data("other".utf8)))
        #expect(throws: (any Error).self) { try publicKey.isValidSignature(Data([1, 2, 3]), for: message) }
    }

    @Test func testSignsWithAKeyItMade() throws {
        let key = try PrivateKeyMaterial.make(.p256V1)
        #expect(key.bytes.count == 32)
        let publicKey = try #require(PublicKeyMaterial(try key.publicKey))
        #expect(try publicKey.isValidSignature(key.signature(for: message), for: message))
        #expect(try key != .make(.p256V1))
    }

    @Test(arguments: [Data(), Data(repeating: 1, count: 16), P256KeyVector.x963PrivateKey])
    func testRejectsOtherPrivateKeyBytes(bytes: Data) {
        let key = PrivateKeyMaterial(suiteID: .p256V1, bytes: bytes)
        #expect(throws: (any Error).self) { try key.publicKey }
        #expect(throws: (any Error).self) { try key.signature(for: message) }
    }

    /// Only one suite exists so far. A new one is checked here as soon as it is added.
    @Test(arguments: SignatureSuiteID.allCases)
    func testOnlyP256KeysAreWrittenWithoutATag(suiteID: SignatureSuiteID) throws {
        let key = PrivateKeyMaterial(suiteID: suiteID, bytes: P256KeyVector.privateKey)
        if suiteID == .p256V1 {
            #expect(try key.untaggedP256Bytes == P256KeyVector.privateKey)
        } else {
            #expect(throws: PrivateKeyMaterial.UntaggedStorageError.notP256) { try key.untaggedP256Bytes }
        }
    }

    @Test func testReadsRawAndX963PrivateKeysForMigration() {
        #expect(P256SignatureSuite.rawPrivateKey(fromRawOrX963: P256KeyVector.privateKey) == P256KeyVector.privateKey)
        #expect(P256SignatureSuite.rawPrivateKey(fromRawOrX963: P256KeyVector.x963PrivateKey) == P256KeyVector.privateKey)
        #expect(P256SignatureSuite.rawPrivateKey(fromRawOrX963: Data(repeating: 1, count: 16)) == nil)
    }
}
