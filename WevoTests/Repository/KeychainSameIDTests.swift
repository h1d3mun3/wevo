//
//  KeychainSameIDTests.swift
//  WevoTests
//

import Foundation
import Security
import Testing
@testable import Wevo

// Only on a simulator, like the other tests that write to the Keychain.
#if targetEnvironment(simulator)

/// A P-256 identity and a tagged one under the same ID, which sync can bring together. What is done
/// to one of them must neither use nor change the items of the other.
struct KeychainSameIDTests {
    private let services = KeychainServices(prefix: "WevoTests.\(UUID().uuidString)")
    private let id = UUID()
    private let p256Key = try! PrivateKeyMaterial.make(.p256V1)
    private let taggedKey = try! PrivateKeyMaterial.make(.mldsa65V1)

    private var repo: KeychainRepositoryImpl { KeychainRepositoryImpl(services: services) }

    private func metadataItems(isTagged: Bool) -> KeychainItems {
        KeychainItems(service: isTagged ? services.taggedMetadata : services.p256Metadata)
    }

    private func privateKeyItems(isTagged: Bool) -> KeychainItems {
        KeychainItems(service: isTagged ? services.taggedPrivateKey : services.p256PrivateKey)
    }

    /// The tagged one is made on "another device" and copied, because creating it here is refused.
    private func createBoth() throws {
        let otherServices = KeychainServices(prefix: "WevoTests.\(UUID().uuidString)")
        let other = KeychainRepositoryImpl(services: otherServices)
        defer { try? other.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "P-256", privateKey: p256Key)
        try other.createIdentity(id: id, nickname: "Tagged", privateKey: taggedKey)
        for (from, to) in [
            (otherServices.taggedMetadata, services.taggedMetadata),
            (otherServices.taggedPrivateKey, services.taggedPrivateKey)
        ] {
            try KeychainItems(service: to).add(KeychainItems(service: from).data(id: id), id: id)
        }
    }

    private func identity(isTagged: Bool) throws -> Identity {
        let identities = try repo.getIdentities(id: id)
        return try #require(isTagged ? identities.tagged : identities.p256)
    }

    private func delete(_ items: KeychainItems) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: items.service,
            kSecAttrAccount as String: id.uuidString,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        try #require(SecItemDelete(query as CFDictionary) == errSecSuccess)
    }

    private func fields(_ data: Data) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    // MARK: - Rename

    @Test(arguments: [false, true])
    func testRenameChangesOnlyTheChosenOne(isTagged: Bool) throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try createBoth()
        let untouched = [metadataItems(isTagged: !isTagged)] + [false, true].map(privateKeyItems)
        let before = try untouched.map { try $0.data(id: id) }

        try repo.updateNickname(id: id, isTagged: isTagged, newNickname: "New")

        #expect(try fields(metadataItems(isTagged: isTagged).data(id: id))["nickname"] as? String == "New")
        #expect(try untouched.map { try $0.data(id: id) } == before)
    }

    @Test(arguments: [false, true])
    func testRenameDoesNotFallBackToTheOther(isTagged: Bool) throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Alice", privateKey: isTagged ? p256Key : taggedKey)

        #expect(throws: KeychainError.itemNotFound) {
            try repo.updateNickname(id: id, isTagged: isTagged, newNickname: "New")
        }
        #expect(try repo.getIdentity(id: id).nickname == "Alice")
    }

    @Test(arguments: [false, true])
    func testRenameKeepsTheFieldsOfALaterVersion(isTagged: Bool) throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Alice", privateKey: isTagged ? taggedKey : p256Key)
        let items = metadataItems(isTagged: isTagged)
        let expected = NSMutableDictionary(dictionary: try fields(items.data(id: id)))
        expected["later"] = ["text": "a/b 約束", "flag": true, "count": 3, "nothing": NSNull(), "list": [1.5]] as NSDictionary
        try items.replace(JSONSerialization.data(withJSONObject: expected), id: id)

        try repo.updateNickname(id: id, isTagged: isTagged, newNickname: "ボブ/Bob")

        expected["nickname"] = "ボブ/Bob"
        #expect(try fields(items.data(id: id)) == expected)
        #expect(try repo.getIdentity(id: id).nickname == "ボブ/Bob")
    }

    @Test(arguments: ["not json", "{}", "[]"])
    func testRenameLeavesUnreadableMetadataAsItIs(stored: String) throws {
        defer { try? repo.deleteAllIdentityKeys() }
        let items = metadataItems(isTagged: false)
        try items.add(Data(stored.utf8), id: id)

        #expect(throws: (any Error).self) { try repo.updateNickname(id: id, isTagged: false, newNickname: "New") }

        #expect(try items.data(id: id) == Data(stored.utf8))
    }

    // MARK: - Private key

    @Test func testEachIdentityHasItsOwnPrivateKey() throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try createBoth()

        #expect(try repo.getPrivateKey(id: id, isTagged: false) == p256Key)
        #expect(try repo.getPrivateKey(id: id, isTagged: true) == taggedKey)
    }

    /// The other item may not have synced yet, or never will.
    @Test(arguments: [false, true])
    func testTheKeyOfTheOtherIsNotUsedWhenItsOwnIsMissing(isTagged: Bool) throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try createBoth()
        let identity = try identity(isTagged: isTagged)
        try delete(privateKeyItems(isTagged: isTagged))

        #expect(throws: KeychainError.itemNotFound) { try repo.getPrivateKey(id: id, isTagged: isTagged) }
        #expect(throws: KeychainError.itemNotFound) { try repo.signMessage(Data("message".utf8), as: identity) }
    }

    @Test(arguments: [false, true])
    func testSignsWithTheKeyOfTheChosenOne(isTagged: Bool) throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try createBoth()
        let identity = try identity(isTagged: isTagged)
        let message = Data("message".utf8)

        let signature = try repo.signMessage(message, as: identity)

        #expect(repo.isValidSignature(signature, for: message, publicKey: try (isTagged ? taggedKey : p256Key).publicKey))
    }

    @Test func testExportTakesTheKeyOfTheChosenOne() throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try createBoth()
        let passphrase = "correct-horse-battery"
        let useCase = ExportIdentityUseCaseImpl(keychainRepository: repo)

        let url = try useCase.execute(identity: identity(isTagged: false), passphrase: passphrase)
        defer { try? FileManager.default.removeItem(at: url) }
        let export = try ImportIdentityFromExportUseCaseImpl(keychainRepository: repo).readFromFile(url: url)
        #expect(try IdentityExportCrypto.decrypt(
            sealed: #require(Data(base64Encoded: export.sealed)), salt: #require(Data(base64Encoded: export.salt)),
            iterations: export.iterations, passphrase: passphrase
        ) == p256Key.bytes)

        // Its key has no file format yet. The P-256 one must not be written in its place.
        #expect(throws: PrivateKeyMaterial.UntaggedStorageError.notP256) {
            try useCase.execute(identity: identity(isTagged: true), passphrase: passphrase)
        }
    }

    // MARK: - Propose

    @Test(arguments: [false, true])
    func testCreatesAProposeAsTheChosenOne(isTagged: Bool) async throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try createBoth()
        let identity = try identity(isTagged: isTagged)
        let counterparty = try PrivateKeyMaterial.make(isTagged ? .mldsa65V1 : .p256V1).publicKey
        let spaces = MockSpaceRepository(), proposes = MockProposeRepository()
        spaces.fetchByIDResult = Space(
            id: UUID(), name: "Space", url: "", defaultIdentityID: id, orderIndex: 0, createdAt: .now, updatedAt: .now
        )

        try await CreateProposeUseCaseImpl(keychainRepository: repo, spaceRepository: spaces, proposeRepository: proposes)
            .execute(identity: identity, spaceID: UUID(), message: "message", counterpartyPublicKey: counterparty)

        let propose = try #require(proposes.createdPropose)
        #expect(try propose.creatorPublicKey == (isTagged ? taggedKey : p256Key).publicKey)
        #expect(propose.signatureVersion == (isTagged ? 2 : 1))
        #expect(repo.isValidSignature(
            propose.creatorSignature, for: try ProposeMessages(propose).proposed, publicKey: propose.creatorPublicKey
        ))
    }

    // MARK: - Create and import

    /// The metadata of the other may still have to sync.
    @Test(arguments: [false, true])
    func testCreateRefusesAnIDThatHasAPrivateKeyOfTheOtherKind(isTagged: Bool) throws {
        defer { try? repo.deleteAllIdentityKeys() }
        let stored = Data("{}".utf8)
        try privateKeyItems(isTagged: !isTagged).add(stored, id: id)

        #expect(throws: KeychainError.duplicateItem) {
            try repo.createIdentity(id: id, nickname: "Alice", privateKey: isTagged ? taggedKey : p256Key)
        }

        #expect(try privateKeyItems(isTagged: !isTagged).data(id: id) == stored)
        for items in [metadataItems(isTagged: false), metadataItems(isTagged: true), privateKeyItems(isTagged: isTagged)] {
            #expect(throws: KeychainError.itemNotFound) { try items.data(id: id) }
        }
    }

    /// Whether or not there is a P-256 identity to replace.
    @Test(arguments: [false, true])
    func testImportRefusesAnIDThatHasATaggedPrivateKey(hasP256: Bool) throws {
        defer { try? repo.deleteAllIdentityKeys() }
        if hasP256 { try repo.createIdentity(id: id, nickname: "Old Key", privateKey: p256Key) }
        let stored = Data("{}".utf8)
        try privateKeyItems(isTagged: true).add(stored, id: id)
        let p256Items = [metadataItems(isTagged: false), privateKeyItems(isTagged: false)]
        let before = p256Items.map { try? $0.data(id: id) }
        let (export, _) = try ImportIdentityFromExportUseCaseTests.makeEncryptedExport(id: id, passphrase: "pass1234abcd")

        for confirmed in [false, true] {
            #expect(throws: ImportIdentityFromExportUseCaseError.existingIdentityCannotBeReplaced) {
                try ImportIdentityFromExportUseCaseImpl(keychainRepository: repo)
                    .execute(exportData: export, passphrase: "pass1234abcd", overwriteConfirmed: confirmed)
            }
        }
        // Also without the check in the use case, which ignores a failed read.
        #expect(throws: KeychainError.duplicateItem) {
            let key = try PrivateKeyMaterial.make(.p256V1)
            try repo.replaceIdentity(id: id, nickname: "New Key", publicKey: key.publicKey, privateKey: key)
        }

        #expect(p256Items.map { try? $0.data(id: id) } == before)
        #expect(try privateKeyItems(isTagged: true).data(id: id) == stored)
    }

    // MARK: - Default identity of a space

    /// A space has only an ID, which means the P-256 one, as in older releases.
    @Test func testTheDefaultOfASpaceIsTheP256One() throws {
        defer { try? repo.deleteAllIdentityKeys() }
        try createBoth()
        let space = Space(
            id: UUID(), name: "Space", url: "", defaultIdentityID: id, orderIndex: 0, createdAt: .now, updatedAt: .now
        )

        let identity = try GetDefaultIdentityForSpaceUseCaseImpl(keychainRepository: repo).execute(space: space)

        #expect(identity?.rowID == RecordRowID(id: id, isTagged: false))
    }
}

#endif
