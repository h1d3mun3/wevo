//
//  ContactPublicKeyTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// Every way to give a contact a key takes the keys that Wevo can verify with, and no others (#170).
struct ContactPublicKeyTests {
    nonisolated private static let p256 = [P256KeyVector.jwk] + P256KeyVector.otherVerifiableSpellings
    nonisolated private static let mldsa = SignedMessageV2Vectors.shared.keys[0].publicKey
    nonisolated private static let unusable = P256KeyVector.unverifiable + [
        // Any other spelling than the canonical one, and a key that is too short.
        mldsa.replacingOccurrences(of: ",", with: ", "),
        #"{"alg":"ML-DSA-65","kty":"AKP","pub":"AAAA"}"#,
        P256KeyVector.jwk.replacingOccurrences(of: #""EC""#, with: #""AKP""#),
    ]

    private let repository = MockContactRepository()

    private func edit(_ contact: Contact, nickname: String, publicKey: String) throws {
        repository.fetchByIDResult = contact
        try EditContactUseCaseImpl(
            contactRepository: repository, getContactUseCase: GetContactUseCaseImpl(contactRepository: repository)
        ).execute(id: contact.id, nickname: nickname, publicKey: publicKey)
    }

    private func contact(publicKey: String) -> Contact {
        Contact(id: UUID(), nickname: "Alice", publicKey: publicKey, createdAt: .now)
    }

    private func importedFile(version: Int = 1, publicKey: String) throws -> ContactExportData {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("contact-\(UUID()).wevo-contact")
        try encoder.encode(ContactExportData(version: version, publicKey: publicKey, exportedAt: .now)).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try ImportContactFromExportUseCaseImpl(contactRepository: repository).readFromFile(url: url)
    }

    // MARK: - Usable keys, which are stored exactly as given

    @Test(arguments: p256)
    func testAcceptsEverySpellingOfAP256Key(key: String) throws {
        try CreateContactUseCaseImpl(contactRepository: repository).execute(nickname: "Alice", publicKey: key)
        #expect(repository.createdContact?.publicKey == key)

        try edit(contact(publicKey: testKey("old")), nickname: "Alice", publicKey: key)
        #expect(repository.updatedContact?.publicKey == key)

        repository.createdContact = nil
        try ImportContactFromExportUseCaseImpl(contactRepository: repository)
            .execute(exportData: importedFile(publicKey: key), nickname: "Alice")
        #expect(repository.createdContact?.publicKey == key)
    }

    /// Pasted text can have whitespace around it.
    @Test func testAcceptsAPastedMLDSAKey() throws {
        try CreateContactUseCaseImpl(contactRepository: repository).execute(nickname: "Alice", publicKey: " \(Self.mldsa)\n")
        #expect(repository.createdContact?.publicKey == Self.mldsa)
    }

    @Test func testImportsAnMLDSAKey() throws {
        try ImportContactFromExportUseCaseImpl(contactRepository: repository)
            .execute(exportData: importedFile(version: 2, publicKey: Self.mldsa), nickname: "Alice")
        #expect(repository.createdContact?.publicKey == Self.mldsa)
    }

    // MARK: - Unusable keys

    @Test(arguments: unusable)
    func testCreateRefuses(key: String) {
        #expect(throws: ContactPublicKeyError.unusable) {
            try CreateContactUseCaseImpl(contactRepository: repository).execute(nickname: "Alice", publicKey: key)
        }
        #expect(!repository.createCalled)
    }

    @Test(arguments: unusable)
    func testEditRefusesNewKey(key: String) {
        #expect(throws: ContactPublicKeyError.unusable) {
            try edit(contact(publicKey: testKey("old")), nickname: "Alice", publicKey: key)
        }
        // Also when the present key is unusable itself.
        #expect(throws: ContactPublicKeyError.unusable) {
            try edit(contact(publicKey: "typed text"), nickname: "Alice", publicKey: key)
        }
        #expect(!repository.updateCalled)
    }

    @Test(arguments: unusable)
    func testImportRefuses(key: String) {
        expectImportRefuses(version: 1, key: key)
        expectImportRefuses(version: 2, key: key)
    }

    /// The version stands for the kind of key (Decision 0008).
    @Test func testImportRefusesAKeyThatDoesNotFitTheVersion() {
        expectImportRefuses(version: 1, key: Self.mldsa)
        expectImportRefuses(version: 2, key: P256KeyVector.jwk)
    }

    private func expectImportRefuses(version: Int, key: String) {
        #expect(throws: ImportFileError.unreadable) { try importedFile(version: version, publicKey: key) }
        // Without the check on reading.
        #expect(throws: ImportFileError.unreadable) {
            try ImportContactFromExportUseCaseImpl(contactRepository: repository)
                .execute(exportData: ContactExportData(version: version, publicKey: key, exportedAt: .now), nickname: "Alice")
        }
        #expect(!repository.createCalled)
    }

    // MARK: - Existing contacts

    /// The key may be in a stored propose, so changing the name must not touch it, not even its
    /// surrounding whitespace, which an import does not remove.
    @Test(arguments: unusable + [P256KeyVector.jwk, P256KeyVector.jwk + "\n"])
    func testNameOfExistingContactCanBeChangedWithoutTouchingItsKey(key: String) throws {
        let contact = contact(publicKey: key)

        try edit(contact, nickname: "Bob", publicKey: key)

        #expect(repository.updatedContact?.nickname == "Bob")
        #expect(repository.updatedContact.map { Data($0.publicKey.utf8) } == Data(key.utf8))
    }

    /// Stray whitespace keeps a key from matching the proposes that name it, so removing only that
    /// is a change of the key.
    @Test func testWhitespaceAroundAKeyCanBeCorrected() throws {
        try edit(contact(publicKey: P256KeyVector.jwk + "\n"), nickname: "Alice", publicKey: P256KeyVector.jwk)
        #expect(repository.updatedContact?.publicKey == P256KeyVector.jwk)
    }

    @Test func testUnusableKeyCanBeReplaced() throws {
        try edit(contact(publicKey: P256KeyVector.rawBase64), nickname: "Alice", publicKey: P256KeyVector.jwk)
        #expect(repository.updatedContact?.publicKey == P256KeyVector.jwk)
    }

    @Test func testErrorSaysWhatToDo() {
        #expect(ContactPublicKeyError.unusable.localizedDescription.contains("Share Public Key as Contact"))
    }
}
