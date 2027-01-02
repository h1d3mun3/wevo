//
//  ImportProposeUseCaseTests.swift
//  WevoTests
//

import Testing
import Foundation
@testable import Wevo

struct ImportProposeUseCaseTests {

    // MARK: - Helpers

    private func makePropose(
        id: UUID = UUID(),
        spaceID: UUID = UUID(),
        message: String = "Test message",
        creatorPublicKey: String = testKey("creatorPubKey"),
        creatorSignature: String = "creatorSig",
        counterpartyPublicKey: String = testKey("counterpartyPubKey"),
        counterpartySignSignature: String? = nil,
        counterpartySignTimestamp: String? = nil,
        counterpartyHonorSignature: String? = nil,
        counterpartyHonorTimestamp: String? = nil,
        counterpartyPartSignature: String? = nil,
        counterpartyPartTimestamp: String? = nil,
        creatorHonorSignature: String? = nil,
        creatorHonorTimestamp: String? = nil,
        creatorPartSignature: String? = nil,
        creatorPartTimestamp: String? = nil,
        signatureVersion: Int = 1
    ) -> Propose {
        Propose(
            id: id,
            spaceID: spaceID,
            message: message,
            creatorPublicKey: creatorPublicKey,
            creatorSignature: creatorSignature,
            counterpartyPublicKey: counterpartyPublicKey,
            counterpartySignSignature: counterpartySignSignature,
            counterpartySignTimestamp: counterpartySignTimestamp,
            counterpartyHonorSignature: counterpartyHonorSignature,
            counterpartyHonorTimestamp: counterpartyHonorTimestamp,
            counterpartyPartSignature: counterpartyPartSignature,
            counterpartyPartTimestamp: counterpartyPartTimestamp,
            creatorHonorSignature: creatorHonorSignature,
            creatorHonorTimestamp: creatorHonorTimestamp,
            creatorPartSignature: creatorPartSignature,
            creatorPartTimestamp: creatorPartTimestamp,
            signatureVersion: signatureVersion,
            createdAt: Date(),
            updatedAt: Date()
        )
    }

    private func makeUseCase(
        proposeRepository: MockProposeRepository? = nil,
        keychainRepository: (any KeychainRepository)? = nil
    ) -> ImportProposeUseCaseImpl {
        ImportProposeUseCaseImpl(
            proposeRepository: proposeRepository ?? MockProposeRepository(),
            keychainRepository: keychainRepository ?? MockKeychainRepository()
        )
    }

    // MARK: - New propose (create path)

    @Test func testNewProposeCallsCreate() throws {
        let mock = MockProposeRepository()
        let useCase = makeUseCase(proposeRepository: mock)
        let incoming = makePropose()
        let spaceID = UUID()

        try useCase.execute(propose: incoming, spaceID: spaceID)

        #expect(mock.createCalled == true)
        #expect(mock.updateCalled == false)
    }

    @Test func testNewProposeUsesGivenSpaceID() throws {
        let mock = MockProposeRepository()
        let useCase = makeUseCase(proposeRepository: mock)
        let incoming = makePropose()
        let spaceID = UUID()

        try useCase.execute(propose: incoming, spaceID: spaceID)

        #expect(mock.createdSpaceID == spaceID)
    }

    @Test func testCreateErrorThrowsFailedToSave() throws {
        let mock = MockProposeRepository()
        mock.createError = NSError(domain: "test", code: 1)
        let useCase = makeUseCase(proposeRepository: mock)

        #expect(throws: ImportProposeUseCaseError.failedToSave) {
            try useCase.execute(propose: makePropose(), spaceID: UUID())
        }
    }

    /// A propose that could not be looked up may well exist, so creating it could make a second one.
    @Test(arguments: [
        ProposeRepositoryError.fetchError(NSError(domain: "test", code: 1)),
        NSError(domain: "test", code: 1),
    ] as [any Error])
    func testLookupErrorThrowsFailedToSaveAndStoresNothing(error: any Error) throws {
        let mock = MockProposeRepository()
        mock.fetchByIDError = error
        let useCase = makeUseCase(proposeRepository: mock)

        #expect(throws: ImportProposeUseCaseError.failedToSave) {
            try useCase.execute(propose: makePropose(), spaceID: UUID())
        }
        #expect(mock.createCalled == false)
        #expect(mock.updateCalled == false)
    }

    // MARK: - Existing propose (update/merge path)

    @Test func testExistingProposeCallsUpdate() throws {
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID)
        let useCase = makeUseCase(proposeRepository: mock)

        try useCase.execute(propose: makePropose(id: proposeID), spaceID: UUID())

        #expect(mock.updateCalled == true)
        #expect(mock.createCalled == false)
    }

    @Test func testExistingProposePreservesLocalSpaceID() throws {
        let mock = MockProposeRepository()
        let proposeID = UUID()
        let localSpaceID = UUID()
        let incomingSpaceID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID, spaceID: localSpaceID)
        let useCase = makeUseCase(proposeRepository: mock)

        try useCase.execute(propose: makePropose(id: proposeID, spaceID: incomingSpaceID), spaceID: incomingSpaceID)

        #expect(mock.updatedPropose?.spaceID == localSpaceID)
    }

    @Test func testMergeRejectsMismatchedContentHash() throws {
        // A file reusing a known Propose ID but carrying DIFFERENT content (hence a different
        // payloadHash) is not the same agreement. It must be rejected, not merged — otherwise its
        // signatures would be grafted onto the local record while a different message is displayed.
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID, message: "Original message")
        let useCase = makeUseCase(proposeRepository: mock)

        #expect(throws: ImportProposeUseCaseError.conflictingProposeIdentity) {
            try useCase.execute(propose: makePropose(id: proposeID, message: "Different message"), spaceID: UUID())
        }
        #expect(mock.updateCalled == false)
    }

    @Test func testMergeSucceedsWhenContentHashMatches() throws {
        // Same ID and same content (the legitimate "creator receives back a signed copy" case)
        // still merges normally.
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID, message: "Same message")
        let useCase = makeUseCase(proposeRepository: mock)

        try useCase.execute(propose: makePropose(id: proposeID, message: "Same message"), spaceID: UUID())

        #expect(mock.updateCalled == true)
        #expect(mock.updatedPropose?.message == "Same message")
    }

    @Test func testIncomingCounterpartySignatureIsMerged() throws {
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID, counterpartySignSignature: nil)
        let useCase = makeUseCase(proposeRepository: mock)
        let incoming = makePropose(id: proposeID, counterpartySignSignature: "newSig", counterpartySignTimestamp: "2026-01-01T00:00:00Z")

        try useCase.execute(propose: incoming, spaceID: UUID())

        #expect(mock.updatedPropose?.counterpartySignSignature == "newSig")
        #expect(mock.updatedPropose?.counterpartySignTimestamp == "2026-01-01T00:00:00Z")
    }

    @Test func testLocalSignaturePreservedWhenIncomingIsNil() throws {
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID, counterpartySignSignature: "existingSig", counterpartySignTimestamp: "2026-01-01T00:00:00Z")
        let useCase = makeUseCase(proposeRepository: mock)
        let incoming = makePropose(id: proposeID, counterpartySignSignature: nil, counterpartySignTimestamp: nil)

        try useCase.execute(propose: incoming, spaceID: UUID())

        #expect(mock.updatedPropose?.counterpartySignSignature == "existingSig")
        #expect(mock.updatedPropose?.counterpartySignTimestamp == "2026-01-01T00:00:00Z")
    }

    private typealias Field = WritableKeyPath<Propose, String?>
    /// The signature and timestamp of every transition.
    private let transitions: [(Field, Field)] = [
        (\.counterpartySignSignature, \.counterpartySignTimestamp),
        (\.counterpartyHonorSignature, \.counterpartyHonorTimestamp),
        (\.counterpartyPartSignature, \.counterpartyPartTimestamp),
        (\.counterpartyDissolveSignature, \.counterpartyDissolveTimestamp),
        (\.creatorHonorSignature, \.creatorHonorTimestamp),
        (\.creatorPartSignature, \.creatorPartTimestamp),
        (\.creatorDissolveSignature, \.creatorDissolveTimestamp),
    ]

    /// They only make sense together, so the merged pair is always from one side.
    @Test(arguments: [
        (stored: ["local", "1"], incoming: [nil, "2"], merged: ["local", "1"]),
        (stored: ["local", "1"], incoming: [nil, nil], merged: ["local", "1"]),
        (stored: ["local", "1"], incoming: ["file", "2"], merged: ["file", "2"]),
        (stored: [nil, nil], incoming: ["file", "2"], merged: ["file", "2"]),
        (stored: [nil, nil], incoming: [nil, "2"], merged: [nil, nil]),
    ] as [(stored: [String?], incoming: [String?], merged: [String?])])
    func testMergeTakesASignatureAndItsTimestampTogether(
        stored: [String?], incoming: [String?], merged: [String?]
    ) throws {
        for (signature, timestamp) in transitions {
            let mock = MockProposeRepository()
            var local = makePropose(), file = local
            (local[keyPath: signature], local[keyPath: timestamp]) = (stored[0], stored[1])
            (file[keyPath: signature], file[keyPath: timestamp]) = (incoming[0], incoming[1])
            mock.fetchByIDResult = local

            try makeUseCase(proposeRepository: mock).execute(propose: file, spaceID: UUID())

            let result = try #require(mock.updatedPropose)
            #expect([result[keyPath: signature], result[keyPath: timestamp]] == merged, "\(timestamp)")
        }
    }

    @Test func testMergeRejectsMismatchedCreatorKey() throws {
        // An incoming file reusing a known Propose ID but with a different creator key is a
        // forgery attempt: its signatures validate against the attacker's key, not the real one.
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID, creatorPublicKey: testKey("realCreator"))
        let useCase = makeUseCase(proposeRepository: mock)
        let incoming = makePropose(id: proposeID, creatorPublicKey: testKey("attackerCreator"))

        #expect(throws: ImportProposeUseCaseError.conflictingProposeIdentity) {
            try useCase.execute(propose: incoming, spaceID: UUID())
        }
        #expect(mock.updateCalled == false)
    }

    @Test func testMergeRejectsMismatchedCounterpartyKey() throws {
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID, counterpartyPublicKey: testKey("realCounterparty"))
        let useCase = makeUseCase(proposeRepository: mock)
        let incoming = makePropose(id: proposeID, counterpartyPublicKey: testKey("attackerCounterparty"))

        #expect(throws: ImportProposeUseCaseError.conflictingProposeIdentity) {
            try useCase.execute(propose: incoming, spaceID: UUID())
        }
        #expect(mock.updateCalled == false)
    }

    @Test func testUpdateErrorThrowsFailedToSave() throws {
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID)
        mock.updateError = NSError(domain: "test", code: 1)
        let useCase = makeUseCase(proposeRepository: mock)

        #expect(throws: ImportProposeUseCaseError.failedToSave) {
            try useCase.execute(propose: makePropose(id: proposeID), spaceID: UUID())
        }
    }

    // MARK: - Content-hash binding (message must hash to payloadHash)

    @Test func testTamperedMessageRejectedWithContentHashMismatch() throws {
        // Model the attack precisely: take a self-consistent exported Propose and edit ONLY the
        // JSON `message` field, leaving payloadHash (and, in the real world, all signatures) intact.
        // Because Propose decodes `message` and `payloadHash` as independent fields, this yields a
        // record whose displayed content no longer matches the signed hash — which import must
        // reject before storing or displaying it.
        let original = makePropose(message: "I will pay 100 yen")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var json = try JSONSerialization.jsonObject(with: encoder.encode(original)) as! [String: Any]
        json["message"] = "I will pay 10,000,000 yen"   // rewrite content, keep payloadHash
        let tamperedData = try JSONSerialization.data(withJSONObject: json)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tampered = try decoder.decode(Propose.self, from: tamperedData)

        // Sanity: decoding really did decouple message from payloadHash (the bug being defended).
        #expect(tampered.message == "I will pay 10,000,000 yen")
        #expect(tampered.payloadHash == "I will pay 100 yen".sha256HashedString)

        let mock = MockProposeRepository()
        let useCase = makeUseCase(proposeRepository: mock)
        #expect(throws: ImportProposeUseCaseError.contentHashMismatch) {
            try useCase.execute(propose: tampered, spaceID: UUID())
        }
        #expect(mock.createCalled == false)
        #expect(mock.updateCalled == false)
    }

    // MARK: - Signature verification

    @Test func testInvalidCreatorSignatureThrowsInvalidSignature() throws {
        let mockKeychain = MockKeychainRepository()
        mockKeychain.verifySignatureResult = false
        let useCase = makeUseCase(keychainRepository: mockKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(propose: makePropose(), spaceID: UUID())
        }
    }

    @Test func testInvalidCounterpartySignSignatureThrowsInvalidSignature() throws {
        // creator passes, counterparty sign fails
        let failingKeychain = MockKeychainRepositoryWithCallCount()
        failingKeychain.resultsPerCall = [true, false]  // creator: pass, sign: fail

        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID)
        let useCase = ImportProposeUseCaseImpl(
            proposeRepository: mock,
            keychainRepository: failingKeychain
        )
        let incoming = makePropose(
            id: proposeID,
            counterpartySignSignature: "fakeSig",
            counterpartySignTimestamp: "2026-01-01T00:00:00Z"
        )

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(propose: incoming, spaceID: UUID())
        }
    }

    @Test func testMissingTimestampWithSignatureThrowsInvalidSignature() throws {
        // counterpartySignSignature present but counterpartySignTimestamp is nil
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID)
        let useCase = makeUseCase(proposeRepository: mock)
        let incoming = makePropose(
            id: proposeID,
            counterpartySignSignature: "someSig",
            counterpartySignTimestamp: nil  // timestamp missing — invalid
        )

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(propose: incoming, spaceID: UUID())
        }
    }

    @Test func testVerifySignatureThrowingTreatedAsInvalid() throws {
        let mockKeychain = MockKeychainRepository()
        mockKeychain.verifySignatureError = NSError(domain: "test", code: 1)
        let useCase = makeUseCase(keychainRepository: mockKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(propose: makePropose(), spaceID: UUID())
        }
    }

    // MARK: - signatureVersion

    @Test func testMergeRejectsAnotherSignatureVersion() throws {
        let mock = MockProposeRepository()
        let proposeID = UUID()
        mock.fetchByIDResult = makePropose(id: proposeID, signatureVersion: 2)
        let useCase = makeUseCase(proposeRepository: mock)

        #expect(throws: ImportProposeUseCaseError.conflictingProposeIdentity) {
            try useCase.execute(propose: makePropose(id: proposeID), spaceID: UUID())
        }
        #expect(mock.updatedPropose == nil)
    }

    // MARK: - Counterparty honor/part signature verification

    @Test func testInvalidCounterpartyHonorSignatureThrowsInvalidSignature() throws {
        // creator: pass, counterparty sign: pass, counterparty honor: fail
        let failingKeychain = MockKeychainRepositoryWithCallCount()
        failingKeychain.resultsPerCall = [true, true, false]
        let useCase = makeUseCase(keychainRepository: failingKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(
                propose: makePropose(
                    counterpartySignSignature: "signSig",
                    counterpartySignTimestamp: "2026-01-01T00:00:00Z",
                    counterpartyHonorSignature: "fakeSig",
                    counterpartyHonorTimestamp: "2026-01-02T00:00:00Z"
                ),
                spaceID: UUID()
            )
        }
    }

    @Test func testMissingCounterpartyHonorTimestampThrowsInvalidSignature() throws {
        let mockKeychain = MockKeychainRepository()
        mockKeychain.verifySignatureResult = true
        let useCase = makeUseCase(keychainRepository: mockKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(
                propose: makePropose(
                    counterpartyHonorSignature: "someSig",
                    counterpartyHonorTimestamp: nil
                ),
                spaceID: UUID()
            )
        }
    }

    @Test func testInvalidCounterpartyPartSignatureThrowsInvalidSignature() throws {
        // creator: pass, counterparty sign: pass, counterparty part: fail
        let failingKeychain = MockKeychainRepositoryWithCallCount()
        failingKeychain.resultsPerCall = [true, true, false]
        let useCase = makeUseCase(keychainRepository: failingKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(
                propose: makePropose(
                    counterpartySignSignature: "signSig",
                    counterpartySignTimestamp: "2026-01-01T00:00:00Z",
                    counterpartyPartSignature: "fakeSig",
                    counterpartyPartTimestamp: "2026-01-02T00:00:00Z"
                ),
                spaceID: UUID()
            )
        }
    }

    @Test func testMissingCounterpartyPartTimestampThrowsInvalidSignature() throws {
        let mockKeychain = MockKeychainRepository()
        mockKeychain.verifySignatureResult = true
        let useCase = makeUseCase(keychainRepository: mockKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(
                propose: makePropose(
                    counterpartyPartSignature: "someSig",
                    counterpartyPartTimestamp: nil
                ),
                spaceID: UUID()
            )
        }
    }

    // MARK: - Creator honor/part signature verification

    @Test func testInvalidCreatorHonorSignatureThrowsInvalidSignature() throws {
        // creator: pass, counterparty sign: pass, creator honor: fail
        let failingKeychain = MockKeychainRepositoryWithCallCount()
        failingKeychain.resultsPerCall = [true, true, false]
        let useCase = makeUseCase(keychainRepository: failingKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(
                propose: makePropose(
                    counterpartySignSignature: "signSig",
                    counterpartySignTimestamp: "2026-01-01T00:00:00Z",
                    creatorHonorSignature: "fakeSig",
                    creatorHonorTimestamp: "2026-01-02T00:00:00Z"
                ),
                spaceID: UUID()
            )
        }
    }

    @Test func testMissingCreatorHonorTimestampThrowsInvalidSignature() throws {
        let mockKeychain = MockKeychainRepository()
        mockKeychain.verifySignatureResult = true
        let useCase = makeUseCase(keychainRepository: mockKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(
                propose: makePropose(
                    creatorHonorSignature: "someSig",
                    creatorHonorTimestamp: nil
                ),
                spaceID: UUID()
            )
        }
    }

    @Test func testInvalidCreatorPartSignatureThrowsInvalidSignature() throws {
        // creator: pass, counterparty sign: pass, creator part: fail
        let failingKeychain = MockKeychainRepositoryWithCallCount()
        failingKeychain.resultsPerCall = [true, true, false]
        let useCase = makeUseCase(keychainRepository: failingKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(
                propose: makePropose(
                    counterpartySignSignature: "signSig",
                    counterpartySignTimestamp: "2026-01-01T00:00:00Z",
                    creatorPartSignature: "fakeSig",
                    creatorPartTimestamp: "2026-01-02T00:00:00Z"
                ),
                spaceID: UUID()
            )
        }
    }

    @Test func testMissingCreatorPartTimestampThrowsInvalidSignature() throws {
        let mockKeychain = MockKeychainRepository()
        mockKeychain.verifySignatureResult = true
        let useCase = makeUseCase(keychainRepository: mockKeychain)

        #expect(throws: ImportProposeUseCaseError.invalidSignature) {
            try useCase.execute(
                propose: makePropose(
                    creatorPartSignature: "someSig",
                    creatorPartTimestamp: nil
                ),
                spaceID: UUID()
            )
        }
    }

    // MARK: - readFromFile version check

    private func writeTemp(_ json: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("version-\(UUID().uuidString).wevo-propose")
        try Data(json.utf8).write(to: url)
        return url
    }

    /// A file in today's format, with only the version chosen by the caller.
    private func writeExport(version: Int) throws -> URL {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(
            ProposeExportData(
                version: version,
                propose: makePropose(),
                spaceID: UUID(),
                spaceName: "Space",
                exportedAt: Date()
            )
        )
        return try writeTemp(String(decoding: data, as: UTF8.self))
    }

    @Test func testReadFromFileAcceptsSupportedVersion() throws {
        let url = try writeExport(version: 1)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(try makeUseCase().readFromFile(url: url).version == 1)
    }

    /// The form of `createdAt` is part of what v2 signs. v1 files keep being read in either form.
    @Test(arguments: [
        (1, "2026-12-29T09:08:07.006Z", true),
        (1, "2026-12-29T09:08:07Z", true),
        (2, "2026-12-29T09:08:07.006Z", true),
        (2, "2026-12-29T09:08:07Z", false),
        (2, "2026-02-30T09:08:07.006Z", false),
    ])
    func testReadFromFileChecksCreatedAtOfV2(version: Int, createdAt: String, accepted: Bool) throws {
        let keys = version == 1 ? [testKey("alice"), testKey("bob")] : SignedMessageV2Vectors.shared.keys.map(\.publicKey)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { _, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(createdAt)
        }
        let data = try encoder.encode(ProposeExportData(
            version: version,
            propose: makePropose(creatorPublicKey: keys[0], counterpartyPublicKey: keys[1], signatureVersion: version),
            spaceID: UUID(), spaceName: "Space", exportedAt: Date()
        ))
        let url = try writeTemp(String(decoding: data, as: UTF8.self))
        defer { try? FileManager.default.removeItem(at: url) }

        if accepted {
            #expect(try makeUseCase().readFromFile(url: url).propose.signatureVersion == version)
        } else {
            #expect(throws: ImportFileError.unreadable) { _ = try makeUseCase().readFromFile(url: url) }
        }
    }

    @Test(arguments: [3, 999])
    func testReadFromFileAsksToUpdateForNewerVersion(version: Int) throws {
        let url = try writeExport(version: version)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(throws: ImportFileError.newerVersion) {
            _ = try makeUseCase().readFromFile(url: url)
        }
    }

    /// A newer format need not fit today's structure; it must still be reported as newer.
    @Test(arguments: [
        // Every other field is gone.
        #"{"version": 3}"#,
        // Fields changed type, and required ones are missing.
        #"{"version": 3, "propose": "opaque", "spaceId": 42, "exportedAt": 1789624800}"#,
        // Unknown fields and values.
        #"{"version": 3, "suite": "unknown-suite", "propose": {"signatures": []}}"#
    ])
    func testReadFromFileAsksToUpdateForUndecodableNewerFormat(json: String) throws {
        let url = try writeTemp(json)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(throws: ImportFileError.newerVersion) {
            _ = try makeUseCase().readFromFile(url: url)
        }
    }

    @Test(arguments: [0, -1])
    func testReadFromFileRejectsLowerVersionAsUnreadable(version: Int) throws {
        let url = try writeExport(version: version)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(throws: ImportFileError.unreadable) {
            _ = try makeUseCase().readFromFile(url: url)
        }
    }

    @Test(arguments: ["not json", "", "[]", "{}", #"{"version": "2"}"#, #"{"version": 1}"#, #"{"version": 2}"#])
    func testReadFromFileRejectsBrokenFileAsUnreadable(json: String) throws {
        let url = try writeTemp(json)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(throws: ImportFileError.unreadable) {
            _ = try makeUseCase().readFromFile(url: url)
        }
    }

    @Test func testReadFromFileRejectsMissingFileAsUnreadable() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID()).wevo-propose")

        #expect(throws: ImportFileError.unreadable) {
            _ = try makeUseCase().readFromFile(url: url)
        }
    }

    // MARK: - Messages

    @Test func testOnlyNewerVersionMessageAsksToUpdate() {
        #expect(ImportFileError.newerVersion.localizedDescription.contains("update the app"))
        #expect(!ImportFileError.unreadable.localizedDescription.contains("update"))
    }

    @Test(arguments: [
        ImportProposeUseCaseError.failedToSave,
        .invalidSignature,
        .contentHashMismatch,
        .conflictingProposeIdentity
    ])
    func testEveryImportFailureHasItsOwnMessage(error: ImportProposeUseCaseError) {
        #expect(error.errorDescription?.isEmpty == false)
    }
}
