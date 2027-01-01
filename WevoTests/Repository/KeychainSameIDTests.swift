//
//  KeychainSameIDTests.swift
//  WevoTests
//

import Foundation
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
}

#endif
