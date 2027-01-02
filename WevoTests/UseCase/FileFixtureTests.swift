//
//  FileFixtureTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// The files in `TestVectors/Files`, which every later version has to go on reading. Never make them
/// again: they notice when writing and reading change together.
///
/// They were not written by the app's own code, but by a script with CryptoKit and CommonCrypto, in the
/// format that the app writes. The keys are public test keys, which must never be used for real:
/// `P256KeyVector.privateKey` and the seeds of `SignedMessageV2Vectors`.
struct FileFixtureTests {
    private let passphrase = "fixture passphrase"
    private let vectors = SignedMessageV2Vectors.shared

    private func url(_ name: String) throws -> URL {
        final class BundleToken {}
        return try #require(Bundle(for: BundleToken.self).url(forResource: name, withExtension: nil))
    }

    private func importIdentity(_ name: String) throws -> (file: IdentityEncryptedExport, keychain: MockKeychainRepository) {
        let keychain = MockKeychainRepository()
        let useCase = ImportIdentityFromExportUseCaseImpl(keychainRepository: keychain)
        let file = try useCase.readFromFile(url: url(name))
        #expect(throws: ImportIdentityFromExportUseCaseError.decryptionFailed) {
            try useCase.execute(exportData: file, passphrase: "another passphrase", overwriteConfirmed: false)
        }
        try useCase.execute(exportData: file, passphrase: passphrase, overwriteConfirmed: false)
        return (file, keychain)
    }

    @Test func testP256IdentityOfVersion1() throws {
        let (file, keychain) = try importIdentity("p256.wevo-identity")

        #expect(file.version == 1)
        #expect(file.exportedAt == Date(timeIntervalSince1970: 1_798_859_045))
        #expect(keychain.createdIdentityID == UUID(uuidString: "5B0C1E1A-3F0B-4B5E-9E39-0B6E9B1C2D01"))
        #expect(keychain.createdNickname == "Fixture P-256")
        #expect(keychain.createdPublicKey == P256KeyVector.jwk)
        #expect(keychain.createdPrivateKey == PrivateKeyMaterial(suiteID: .p256V1, bytes: P256KeyVector.privateKey))
    }

    @Test func testMLDSAIdentityOfVersion2() throws {
        let (file, keychain) = try importIdentity("mldsa65.wevo-identity")

        #expect(file.version == 2)
        #expect(file.exportedAt == Date(timeIntervalSince1970: 1_798_859_045))
        #expect(keychain.createdIdentityID == UUID(uuidString: "5B0C1E1A-3F0B-4B5E-9E39-0B6E9B1C2D02"))
        #expect(keychain.createdNickname == "Fixture ML-DSA")
        #expect(keychain.createdPublicKey == vectors.keys[0].publicKey)
        let privateKey = try #require(keychain.createdPrivateKey)
        #expect(privateKey.suiteID == .mldsa65V1)
        // Not the seed alone, which is its first half.
        #expect(privateKey.bytes.count == 64)
        #expect(privateKey.bytes.prefix(32).hexString == vectors.keys[0].seed)
        #expect(try privateKey.publicKey == vectors.keys[0].publicKey)
    }

    @Test func testMLDSAContactOfVersion2() throws {
        let contacts = MockContactRepository()
        let useCase = ImportContactFromExportUseCaseImpl(contactRepository: contacts)
        let file = try useCase.readFromFile(url: url("mldsa65.wevo-contact"))
        try useCase.execute(exportData: file, nickname: "Alice")

        #expect(file.version == 2)
        #expect(file.exportedAt == Date(timeIntervalSince1970: 1_798_859_045))
        #expect(contacts.createdContact?.publicKey == vectors.keys[0].publicKey)
    }

    /// Importing verifies the signatures, which cover the ID, the message, both keys and `createdAt`.
    @Test func testMLDSAProposeOfVersion2() throws {
        let proposes = MockProposeRepository(), spaceID = UUID()
        let useCase = ImportProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: KeychainRepositoryImpl())
        let file = try useCase.readFromFile(url: url("mldsa65.wevo-propose"))
        try useCase.execute(propose: file.propose, spaceID: spaceID)

        #expect(file.version == 2)
        #expect(file.spaceName == "Fixture Space")
        let propose = try #require(proposes.createdPropose), expected = try vectors.localPropose(operations: vectors.operations)
        #expect(propose.id == expected.id)
        #expect(propose.message == expected.message)
        #expect(propose.counterpartySignSignature == expected.counterpartySignSignature)
        #expect(propose.counterpartyHonorSignature == expected.counterpartyHonorSignature)
        #expect(propose.creatorPartSignature == expected.creatorPartSignature)
        #expect(propose.verifiedLocalStatus(verify: KeychainRepositoryImpl().isValidSignature) == .dissolved)
    }
}
