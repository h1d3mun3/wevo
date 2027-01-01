//
//  SignedMessageV2CreationTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// Creating v2 proposes and sending them, and that v1 requests stay the same.
struct SignedMessageV2CreationTests {
    private let proposes = MockProposeRepository()
    private let client = MockProposeAPIClient()

    private func create(as keychain: MockKeychainRepository, counterparty: String) async throws -> Propose {
        let spaces = MockSpaceRepository()
        spaces.fetchByIDResult = Space(
            id: UUID(), name: "Space", urls: ["https://example.com"], defaultIdentityID: nil, orderIndex: 0,
            createdAt: .now, updatedAt: .now
        )
        try await CreateProposeUseCaseImpl(
            keychainRepository: keychain, spaceRepository: spaces, proposeRepository: proposes, apiClient: client
        ).execute(identity: keychain.identity, spaceID: UUID(), message: "message", counterpartyPublicKey: counterparty)
        return try #require(proposes.createdPropose)
    }

    private func sentFields() throws -> [String: Any] {
        let input = try #require(client.createProposeInput)
        return try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(input)) as? [String: Any])
    }

    // MARK: - v2

    /// Every step with new keys, as two devices would do it.
    @Test func testRoundTrip() async throws {
        let creator = try MockKeychainRepository.holding(.make(.mldsa65V1))
        let counterparty = try MockKeychainRepository.holding(.make(.mldsa65V1))
        let counterpartyKey = counterparty.identity.publicKey

        let created = try await create(as: creator, counterparty: counterpartyKey)
        #expect(created.signatureVersion == 2)

        let received = MockProposeRepository()
        try ImportProposeUseCaseImpl(proposeRepository: received, keychainRepository: counterparty)
            .execute(propose: created, spaceID: UUID())
        let imported = try #require(received.createdPropose)
        try await SignProposeUseCaseImpl(keychainRepository: counterparty, proposeRepository: received)
            .execute(propose: imported, identity: counterparty.identity, serverURLs: [])
        let signed = try #require(received.updatedPropose)

        proposes.fetchByIDResult = created
        try ImportProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: creator)
            .execute(propose: signed, spaceID: UUID())
        proposes.fetchByIDResult = proposes.updatedPropose
        try await HonorProposeUseCaseImpl(keychainRepository: creator, proposeRepository: proposes)
            .execute(propose: created, identity: creator.identity, serverURLs: [])
        let honored = try #require(proposes.updatedPropose)
        #expect(honored.creatorHonorSignature != nil)
        #expect(honored.verifiedLocalStatus(verify: creator.isValidSignature) == .signed)

        received.fetchByIDResult = signed
        try await HonorProposeUseCaseImpl(keychainRepository: counterparty, proposeRepository: received)
            .execute(propose: signed, identity: counterparty.identity, serverURLs: [])
        proposes.fetchByIDResult = honored
        try ImportProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: creator)
            .execute(propose: #require(received.updatedPropose), spaceID: UUID())
        #expect(proposes.updatedPropose?.verifiedLocalStatus(verify: creator.isValidSignature) == .honored)
    }

    @Test func testSendsTheVersion() async throws {
        let counterparty = SignedMessageV2Vectors.shared.keys[1].publicKey
        let created = try await create(as: MockKeychainRepository.holding(.make(.mldsa65V1)), counterparty: counterparty)
        let fields = try sentFields()
        #expect(fields["signatureVersion"] as? Int == 2)
        #expect(fields["createdAt"] as? String == ProposeAPIClient.iso8601String(from: created.createdAt))

        client.createProposeInput = nil
        try await ResendProposeToServerUseCaseImpl(apiClient: client)
            .execute(propose: created, serverURLs: ["https://example.com"])
        #expect(try NSDictionary(dictionary: sentFields()) == NSDictionary(dictionary: fields))
    }

    @Test func testCreatedAtIsWholeMilliseconds() async throws {
        let counterparty = SignedMessageV2Vectors.shared.keys[1].publicKey
        let created = try await create(as: MockKeychainRepository.holding(.make(.mldsa65V1)), counterparty: counterparty)
        #expect(created.createdAt == created.createdAt.roundedToSignedMilliseconds)

        for _ in 0..<1000 {
            let date = Date(timeIntervalSince1970: .random(in: 1_700_000_000...4_000_000_000))
            let rounded = date.roundedToSignedMilliseconds
            #expect(abs(rounded.timeIntervalSince(date)) < 0.000_501)
            #expect(rounded.roundedToSignedMilliseconds == rounded)
            #expect(ProposeAPIClient.iso8601String(from: rounded) == ProposeAPIClient.iso8601String(from: date))
        }
    }

    @Test func testSaysWhyParticipantsDoNotFit() async throws {
        let key = SignedMessageV2Vectors.shared.keys[0]
        for (counterparty, reason) in [
            (testKey("bob"), SignedMessageLayout.Unsupported.mixedSuites), (key.publicKey, .creatorIsCounterparty),
        ] {
            await #expect(throws: reason) { try await create(as: MockKeychainRepository.holding(key), counterparty: counterparty) }
        }
        #expect(proposes.createdPropose == nil)
        #expect(!client.createProposeCalled)
    }

    // MARK: - v1

    /// As always: only the message is in whole milliseconds. Several, because a date may happen to be round.
    @Test func testCreatedAtOfP256ProposeIsNotRounded() async throws {
        var dates: [Date] = []
        for _ in 0..<5 {
            dates.append(try await create(as: MockKeychainRepository.holding(.make(.p256V1)), counterparty: testKey("bob")).createdAt)
        }
        #expect(dates.contains { $0 != $0.roundedToSignedMilliseconds })
    }

    @Test func testRequestOfP256ProposeIsUnchanged() async throws {
        let creator = try MockKeychainRepository.holding(.make(.p256V1))
        let created = try await create(as: creator, counterparty: testKey("bob"))
        #expect(created.signatureVersion == 1)
        let expected: [String: Any] = [
            "proposeId": created.id.uuidString,
            "contentHash": "message".sha256HashedString,
            "creatorPublicKey": created.creatorPublicKey,
            "creatorSignature": created.creatorSignature,
            "counterpartyPublicKeys": [testKey("bob")],
            "createdAt": ProposeAPIClient.iso8601String(from: created.createdAt),
        ]
        #expect(try NSDictionary(dictionary: sentFields()) == NSDictionary(dictionary: expected))

        client.createProposeInput = nil
        try await ResendProposeToServerUseCaseImpl(apiClient: client)
            .execute(propose: created, serverURLs: ["https://example.com"])
        #expect(try NSDictionary(dictionary: sentFields()) == NSDictionary(dictionary: expected))
    }
}
