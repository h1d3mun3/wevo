//
//  ProposeFileVersionTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// A propose file has the version of its participants' suite (Decision 0008).
struct ProposeFileVersionTests {
    nonisolated private static let mldsaKeys = SignedMessageV2Vectors.shared.keys.map(\.publicKey)
    nonisolated private static let p256Keys = [testKey("alice"), testKey("bob")]

    private let vectors = SignedMessageV2Vectors.shared
    private let proposes = MockProposeRepository()
    private let space = Space(
        id: UUID(), name: "Space", url: "", defaultIdentityID: nil, orderIndex: 0, createdAt: .now, updatedAt: .now
    )

    /// Verifying does not use the Keychain itself.
    private var importer: ImportProposeUseCaseImpl {
        ImportProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: KeychainRepositoryImpl())
    }

    private func propose(keys: [String], signatureVersion: Int, isTagged: Bool = false) -> Propose {
        Propose(
            id: UUID(), spaceID: UUID(), message: "message", creatorPublicKey: keys[0], creatorSignature: "sig",
            counterpartyPublicKey: keys[1], signatureVersion: signatureVersion,
            createdAt: Date(timeIntervalSince1970: 1_789_624_800), updatedAt: .now, isTagged: isTagged
        )
    }

    /// Writes the file and reads it back, as another version if one is given.
    private func reread(_ propose: Propose, as version: Int? = nil) throws -> ProposeExportData {
        let url = try ExportProposeUseCaseImpl().execute(propose: propose, space: space)
        defer { try? FileManager.default.removeItem(at: url) }
        if let version { try change(url) { $0["version"] = version } }
        return try importer.readFromFile(url: url)
    }

    private func change(_ url: URL, _ edit: (inout [String: Any]) -> Void) throws {
        var file = try json(url)
        edit(&file)
        try JSONSerialization.data(withJSONObject: file).write(to: url)
    }

    private func json(_ url: URL) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    /// With every signature, so that the whole way from one device to another is covered.
    @Test func testV2ProposeSurvivesAVersion2File() throws {
        let propose = try vectors.localPropose(operations: vectors.operations)

        let file = try reread(propose)
        #expect(file.version == 2)
        try importer.execute(propose: file.propose, spaceID: space.id)

        let imported = try #require(proposes.createdPropose)
        #expect(imported.signatureVersion == 2)
        #expect(imported.creatorPublicKey == propose.creatorPublicKey)
        #expect(imported.verifiedLocalStatus(verify: KeychainRepositoryImpl().isValidSignature) == .dissolved)
    }

    /// The names are permanent, and version 1 files are read by every release.
    @Test(arguments: [(p256Keys, 1), (mldsaKeys, 2)])
    func testFields(keys: [String], version: Int) throws {
        let url = try ExportProposeUseCaseImpl()
            .execute(propose: propose(keys: keys, signatureVersion: version, isTagged: version != 1), space: space)
        defer { try? FileManager.default.removeItem(at: url) }

        let file = try json(url)
        #expect(Set(file.keys) == ["version", "propose", "spaceId", "spaceName", "exportedAt"])
        #expect(file["version"] as? Int == version)
        let fields = try #require(file["propose"] as? [String: Any])
        #expect(Set(fields.keys) == [
            "id", "spaceID", "message", "payloadHash", "createdAt", "updatedAt",
            "creatorPublicKey", "creatorSignature", "counterpartyPublicKey", "signatureVersion",
        ])
        #expect(fields["createdAt"] as? String == "2026-09-17T06:00:00.000Z")
    }

    @Test func testAVersionThatDoesNotFitTheProposeIsUnreadable() throws {
        #expect(throws: ImportFileError.unreadable) {
            try reread(propose(keys: Self.p256Keys, signatureVersion: 1), as: 2)
        }
        #expect(throws: ImportFileError.unreadable) {
            try reread(propose(keys: Self.mldsaKeys, signatureVersion: 2), as: 1)
        }
    }

    /// For these no file version is right, and the user should learn why.
    @Test(arguments: [1, 2])
    func testAProposeThatNoVersionFitsIsRefusedWithItsReason(version: Int) throws {
        let cases: [(keys: [String], signatureVersion: Int, error: SignedMessageLayout.Unsupported)] = [
            ([Self.mldsaKeys[0], Self.p256Keys[1]], 2, .mixedSuites),
            ([Self.p256Keys[0], Self.mldsaKeys[1]], 1, .mixedSuites),
            (Self.mldsaKeys, 1, .versionDoesNotFitKeys),
            (Self.p256Keys, 2, .versionDoesNotFitKeys),
            ([Self.mldsaKeys[0], Self.mldsaKeys[0]], 2, .creatorIsCounterparty),
            (Self.mldsaKeys, 3, .unknownVersion),
            // Calls itself ML-DSA, but has P-256 coordinates.
            ([Self.p256Keys[0], P256KeyVector.jwk.replacingOccurrences(of: #""EC""#, with: #""AKP""#)], 1, .versionDoesNotFitKeys),
        ]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        for item in cases {
            let propose = propose(keys: item.keys, signatureVersion: item.signatureVersion)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("fit-\(UUID()).wevo-propose")
            defer { try? FileManager.default.removeItem(at: url) }
            try encoder.encode(ProposeExportData(
                version: version, propose: propose, spaceID: UUID(), spaceName: "Space", exportedAt: .now
            )).write(to: url)

            #expect(throws: item.error) { try importer.readFromFile(url: url) }
            #expect(throws: item.error) { try ExportProposeUseCaseImpl().execute(propose: propose, space: space) }
        }
    }

    /// Releases let a contact have any text as its key (#170), and wrote such a propose to a file.
    @Test func testV1ProposeWithAnUnusableKeyIsStillWrittenAndRead() throws {
        let file = try reread(propose(keys: ["any text", testKey("bob")], signatureVersion: 1))
        #expect(file.version == 1)
        #expect(throws: SignedMessageLayout.Unsupported.versionDoesNotFitKeys) {
            try importer.execute(propose: propose(keys: ["any text", testKey("bob")], signatureVersion: 1), spaceID: space.id)
        }
    }
}
