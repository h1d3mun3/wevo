//
//  ExportIdentityAsContactUseCaseTests.swift
//  WevoTests
//
//  Created by hidemune on 3/12/26.
//

import Testing
import Foundation
@testable import Wevo

struct ExportIdentityAsContactUseCaseTests {

    let identity = Identity(
        id: UUID(),
        nickname: "Alice",
        publicKey: testKey("me")
    )

    @Test func testExportsToWevoContactFile() throws {
        let useCase = ExportIdentityAsContactUseCaseImpl()

        let url = try useCase.execute(identity: identity)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(url.pathExtension == "wevo-contact")
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func testExportedFileContainsCorrectPublicKey() throws {
        let useCase = ExportIdentityAsContactUseCaseImpl()

        let url = try useCase.execute(identity: identity)
        defer { try? FileManager.default.removeItem(at: url) }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let exported = try decoder.decode(ContactExportData.self, from: data)

        #expect(exported.publicKey == identity.publicKey)
    }

    @Test func testExportedFileIsValidJSON() throws {
        let useCase = ExportIdentityAsContactUseCaseImpl()

        let url = try useCase.execute(identity: identity)
        defer { try? FileManager.default.removeItem(at: url) }

        let data = try Data(contentsOf: url)
        #expect(throws: Never.self) {
            _ = try JSONSerialization.jsonObject(with: data)
        }
    }

    /// The names are permanent, and version 1 files are read by every release.
    @Test(arguments: [(testKey("me"), 1), (SignedMessageV2Vectors.shared.keys[0].publicKey, 2)])
    func testTheVersionStandsForTheKindOfKey(publicKey: String, version: Int) throws {
        let identity = Identity(id: UUID(), nickname: "Alice", publicKey: publicKey, isTagged: version != 1)

        let url = try ExportIdentityAsContactUseCaseImpl().execute(identity: identity)
        defer { try? FileManager.default.removeItem(at: url) }

        let file = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(Set(file.keys) == ["version", "publicKey", "exportedAt"])
        #expect(file["version"] as? Int == version)
        #expect(file["publicKey"] as? String == publicKey)
        let read = try ImportContactFromExportUseCaseImpl(contactRepository: MockContactRepository()).readFromFile(url: url)
        #expect(read.publicKey == publicKey)
    }

    @Test(arguments: [P256KeyVector.jwk] + P256KeyVector.otherVerifiableSpellings)
    func testEverySpellingOfAP256KeyIsExportedAsWritten(publicKey: String) throws {
        let identity = Identity(id: UUID(), nickname: "Alice", publicKey: publicKey)

        let url = try ExportIdentityAsContactUseCaseImpl().execute(identity: identity)
        defer { try? FileManager.default.removeItem(at: url) }

        let read = try ImportContactFromExportUseCaseImpl(contactRepository: MockContactRepository()).readFromFile(url: url)
        #expect(read.version == 1)
        #expect(read.publicKey == publicKey)
    }

    /// No import accepts such a file, so it is not written.
    @Test(arguments: P256KeyVector.unverifiable)
    func testAKeyThatCannotBeUsedIsNotExported(publicKey: String) {
        let identity = Identity(id: UUID(), nickname: "Alice", publicKey: publicKey)
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("contact-\(identity.id.uuidString).wevo-contact")

        #expect(throws: UnusablePublicKeyError.self) {
            try ExportIdentityAsContactUseCaseImpl().execute(identity: identity)
        }
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }
}
