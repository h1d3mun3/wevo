//
//  ProposeFieldPreservationTests.swift
//  WevoTests
//

import Testing
import Foundation
@testable import Wevo

/// The use cases that save a changed Propose must change a copy of it. One that built a new Propose
/// instead would drop whatever it did not list, such as `payloadHash` or `isTagged`, so each test
/// compares every stored property of what was saved, not only the ones the use case is about.
struct ProposeFieldPreservationTests {

    private let creatorKey = testKey("creatorKey")
    private let counterpartyKey = testKey("counterpartyKey")

    // MARK: - Use cases

    @Test func testSignChangesOnlyTheSignature() async throws {
        var before = filledPropose()
        before.counterpartySignSignature = nil
        before.counterpartySignTimestamp = nil
        before.counterpartyHonorSignature = nil
        before.counterpartyHonorTimestamp = nil
        clearPart(&before)
        clearDissolve(&before)
        let (keychain, repository) = mocks(signingAs: counterpartyKey)
        let start = Date()

        try await SignProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: repository)
            .execute(propose: before, identity: keychain.identity, serverURLs: [])

        let saved = try #require(repository.updatedPropose)
        var expected = before
        expected.counterpartySignSignature = "newSignature"
        expected.counterpartySignTimestamp = try freshTimestamp(saved.counterpartySignTimestamp, since: start)
        expected.updatedAt = try freshDate(saved.updatedAt, since: start)
        expectSameProperties(saved, expected)
    }

    @Test(arguments: [true, false])
    func testDissolveChangesOnlyTheSignature(isCreator: Bool) async throws {
        var before = filledPropose()
        before.counterpartySignSignature = nil
        before.counterpartySignTimestamp = nil
        clearHonor(&before, ofCreator: isCreator)
        clearPart(&before)
        clearDissolve(&before)
        let (keychain, repository) = mocks(signingAs: isCreator ? creatorKey : counterpartyKey)
        let start = Date()

        try await DissolveProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: repository)
            .execute(propose: before, identity: keychain.identity, serverURLs: [])

        let saved = try #require(repository.updatedPropose)
        var expected = before
        if isCreator {
            expected.creatorDissolveSignature = "newSignature"
            expected.creatorDissolveTimestamp = try freshTimestamp(saved.creatorDissolveTimestamp, since: start)
        } else {
            expected.counterpartyDissolveSignature = "newSignature"
            expected.counterpartyDissolveTimestamp = try freshTimestamp(saved.counterpartyDissolveTimestamp, since: start)
        }
        expected.updatedAt = try freshDate(saved.updatedAt, since: start)
        expectSameProperties(saved, expected)
    }

    @Test(arguments: [true, false])
    func testHonorChangesOnlyTheSignature(isCreator: Bool) async throws {
        var before = filledPropose()
        clearHonor(&before, ofCreator: isCreator)
        clearPart(&before)
        clearDissolve(&before)
        let (keychain, repository) = mocks(signingAs: isCreator ? creatorKey : counterpartyKey)
        let start = Date()

        try await HonorProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: repository)
            .execute(propose: before, identity: keychain.identity, serverURLs: [])

        let saved = try #require(repository.updatedPropose)
        var expected = before
        if isCreator {
            expected.creatorHonorSignature = "newSignature"
            expected.creatorHonorTimestamp = try freshTimestamp(saved.creatorHonorTimestamp, since: start)
        } else {
            expected.counterpartyHonorSignature = "newSignature"
            expected.counterpartyHonorTimestamp = try freshTimestamp(saved.counterpartyHonorTimestamp, since: start)
        }
        expected.updatedAt = try freshDate(saved.updatedAt, since: start)
        expectSameProperties(saved, expected)
    }

    @Test(arguments: [true, false])
    func testPartChangesOnlyTheSignature(isCreator: Bool) async throws {
        var before = filledPropose()
        clearHonor(&before, ofCreator: isCreator)
        clearPart(&before)
        clearDissolve(&before)
        let (keychain, repository) = mocks(signingAs: isCreator ? creatorKey : counterpartyKey)
        let start = Date()

        try await PartProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: repository)
            .execute(propose: before, identity: keychain.identity, serverURLs: [])

        let saved = try #require(repository.updatedPropose)
        var expected = before
        if isCreator {
            expected.creatorPartSignature = "newSignature"
            expected.creatorPartTimestamp = try freshTimestamp(saved.creatorPartTimestamp, since: start)
        } else {
            expected.counterpartyPartSignature = "newSignature"
            expected.counterpartyPartTimestamp = try freshTimestamp(saved.counterpartyPartTimestamp, since: start)
        }
        expected.updatedAt = try freshDate(saved.updatedAt, since: start)
        expectSameProperties(saved, expected)
    }

    /// The file holds the signatures of one side only, so those of the other side are kept.
    @Test(arguments: [true, false])
    func testImportIntoExistingChangesOnlyTheIncomingSignatures(fromCreator: Bool) throws {
        // The imported message must hash to `payloadHash`, so it cannot be a made-up value here.
        let before = filledPropose(payloadHash: nil)
        // Everything but the signatures differs from the local record and must not be taken.
        var incoming = Propose(
            id: before.id,
            spaceID: UUID(),
            message: before.message,
            creatorPublicKey: creatorKey,
            creatorSignature: "incomingCreatorSignature",
            counterpartyPublicKey: counterpartyKey,
            createdAt: Date(timeIntervalSince1970: 3_000),
            updatedAt: Date(timeIntervalSince1970: 4_000)
        )
        if fromCreator {
            incoming.creatorHonorSignature = "incomingHonor"
            incoming.creatorHonorTimestamp = "incomingHonorTime"
            incoming.creatorPartSignature = "incomingPart"
            incoming.creatorPartTimestamp = "incomingPartTime"
            incoming.creatorDissolveSignature = "incomingDissolve"
            incoming.creatorDissolveTimestamp = "incomingDissolveTime"
        } else {
            incoming.counterpartySignSignature = "incomingSign"
            incoming.counterpartySignTimestamp = "incomingSignTime"
            incoming.counterpartyHonorSignature = "incomingHonor"
            incoming.counterpartyHonorTimestamp = "incomingHonorTime"
            incoming.counterpartyPartSignature = "incomingPart"
            incoming.counterpartyPartTimestamp = "incomingPartTime"
            incoming.counterpartyDissolveSignature = "incomingDissolve"
            incoming.counterpartyDissolveTimestamp = "incomingDissolveTime"
        }
        let repository = MockProposeRepository()
        repository.fetchByIDResult = before
        let start = Date()

        try ImportProposeUseCaseImpl(proposeRepository: repository, keychainRepository: MockKeychainRepository())
            .execute(propose: incoming, spaceID: UUID())

        let saved = try #require(repository.updatedPropose)
        var expected = before
        if fromCreator {
            expected.creatorHonorSignature = "incomingHonor"
            expected.creatorHonorTimestamp = "incomingHonorTime"
            expected.creatorPartSignature = "incomingPart"
            expected.creatorPartTimestamp = "incomingPartTime"
            expected.creatorDissolveSignature = "incomingDissolve"
            expected.creatorDissolveTimestamp = "incomingDissolveTime"
        } else {
            expected.counterpartySignSignature = "incomingSign"
            expected.counterpartySignTimestamp = "incomingSignTime"
            expected.counterpartyHonorSignature = "incomingHonor"
            expected.counterpartyHonorTimestamp = "incomingHonorTime"
            expected.counterpartyPartSignature = "incomingPart"
            expected.counterpartyPartTimestamp = "incomingPartTime"
            expected.counterpartyDissolveSignature = "incomingDissolve"
            expected.counterpartyDissolveTimestamp = "incomingDissolveTime"
        }
        expected.updatedAt = try freshDate(saved.updatedAt, since: start)
        expectSameProperties(saved, expected)
    }

    /// The server has every signature, but only those missing locally are taken.
    @Test(arguments: [true, false])
    func testMergeServerSignaturesChangesOnlyTheMissingSignatures(missingCreator: Bool) throws {
        var before = filledPropose()
        if missingCreator {
            clearHonor(&before, ofCreator: true)
            before.creatorPartSignature = nil
            before.creatorPartTimestamp = nil
            before.creatorDissolveSignature = nil
            before.creatorDissolveTimestamp = nil
        } else {
            before.counterpartySignSignature = nil
            before.counterpartySignTimestamp = nil
            clearHonor(&before, ofCreator: false)
            before.counterpartyPartSignature = nil
            before.counterpartyPartTimestamp = nil
            before.counterpartyDissolveSignature = nil
            before.counterpartyDissolveTimestamp = nil
        }
        let serverPropose = HashedPropose(
            id: before.id,
            contentHash: before.payloadHash,
            creatorPublicKey: creatorKey,
            creatorSignature: "serverCreatorSignature",
            counterparties: [ProposeCounterparty(
                publicKey: counterpartyKey,
                signSignature: "serverSign",
                signTimestamp: "serverSignTime",
                honorSignature: "serverHonor",
                honorTimestamp: "serverHonorTime",
                partSignature: "serverPart",
                partTimestamp: "serverPartTime",
                dissolveSignature: "serverDissolve",
                dissolveTimestamp: "serverDissolveTime"
            )],
            honorCreatorSignature: "serverHonor",
            honorCreatorTimestamp: "serverHonorTime",
            partCreatorSignature: "serverPart",
            partCreatorTimestamp: "serverPartTime",
            creatorDissolveSignature: "serverDissolve",
            creatorDissolveTimestamp: "serverDissolveTime",
            status: .dissolved,
            createdAt: Date(timeIntervalSince1970: 3_000),
            updatedAt: Date(timeIntervalSince1970: 4_000)
        )
        let repository = MockProposeRepository()
        repository.fetchByIDResult = before
        let start = Date()

        try MergeServerSignaturesIntoLocalProposeUseCaseImpl(
            proposeRepository: repository,
            keychainRepository: MockKeychainRepository()
        ).execute(propose: before, serverPropose: serverPropose)

        let saved = try #require(repository.updatedPropose)
        var expected = before
        if missingCreator {
            expected.creatorHonorSignature = "serverHonor"
            expected.creatorHonorTimestamp = "serverHonorTime"
            expected.creatorPartSignature = "serverPart"
            expected.creatorPartTimestamp = "serverPartTime"
            expected.creatorDissolveSignature = "serverDissolve"
            expected.creatorDissolveTimestamp = "serverDissolveTime"
        } else {
            expected.counterpartySignSignature = "serverSign"
            expected.counterpartySignTimestamp = "serverSignTime"
            expected.counterpartyHonorSignature = "serverHonor"
            expected.counterpartyHonorTimestamp = "serverHonorTime"
            expected.counterpartyPartSignature = "serverPart"
            expected.counterpartyPartTimestamp = "serverPartTime"
            expected.counterpartyDissolveSignature = "serverDissolve"
            expected.counterpartyDissolveTimestamp = "serverDissolveTime"
        }
        expected.updatedAt = try freshDate(saved.updatedAt, since: start)
        expectSameProperties(saved, expected)
    }

    // MARK: - Helpers

    /// A Propose with no property left empty or at its default, except `isReadOnly`, which these use
    /// cases refuse, and `signatureVersion`, which has only one value they accept. Each test empties
    /// what its use case needs empty.
    private func filledPropose(payloadHash: String? = "storedPayloadHash") -> Propose {
        let propose = Propose(
            id: UUID(),
            spaceID: UUID(),
            message: "message",
            payloadHash: payloadHash,
            creatorPublicKey: creatorKey,
            creatorSignature: "creatorSignature",
            counterpartyPublicKey: counterpartyKey,
            counterpartySignSignature: "counterpartySign",
            counterpartySignTimestamp: "counterpartySignTime",
            counterpartyHonorSignature: "counterpartyHonor",
            counterpartyHonorTimestamp: "counterpartyHonorTime",
            counterpartyPartSignature: "counterpartyPart",
            counterpartyPartTimestamp: "counterpartyPartTime",
            creatorHonorSignature: "creatorHonor",
            creatorHonorTimestamp: "creatorHonorTime",
            creatorPartSignature: "creatorPart",
            creatorPartTimestamp: "creatorPartTime",
            creatorDissolveSignature: "creatorDissolve",
            creatorDissolveTimestamp: "creatorDissolveTime",
            counterpartyDissolveSignature: "counterpartyDissolve",
            counterpartyDissolveTimestamp: "counterpartyDissolveTime",
            createdAt: Date(timeIntervalSince1970: 1_000),
            updatedAt: Date(timeIntervalSince1970: 2_000),
            isTagged: true
        )
        // Fails when an optional property is added to Propose and not given a value here.
        let empty = properties(of: propose).filter { $0.value == "nil" }.keys.sorted()
        #expect(empty == [])
        return propose
    }

    private func clearHonor(_ propose: inout Propose, ofCreator: Bool) {
        if ofCreator {
            propose.creatorHonorSignature = nil
            propose.creatorHonorTimestamp = nil
        } else {
            propose.counterpartyHonorSignature = nil
            propose.counterpartyHonorTimestamp = nil
        }
    }

    private func clearPart(_ propose: inout Propose) {
        propose.creatorPartSignature = nil
        propose.creatorPartTimestamp = nil
        propose.counterpartyPartSignature = nil
        propose.counterpartyPartTimestamp = nil
    }

    private func clearDissolve(_ propose: inout Propose) {
        propose.creatorDissolveSignature = nil
        propose.creatorDissolveTimestamp = nil
        propose.counterpartyDissolveSignature = nil
        propose.counterpartyDissolveTimestamp = nil
    }

    private func mocks(signingAs publicKey: String) -> (MockKeychainRepository, MockProposeRepository) {
        let keychain = MockKeychainRepository()
        keychain.identity = Identity(id: UUID(), nickname: "Signer", publicKey: publicKey)
        keychain.signMessageResult = "newSignature"
        return (keychain, MockProposeRepository())
    }

    /// Every stored property by name, including any added later.
    private func properties(of propose: Propose) -> [String: String] {
        Dictionary(uniqueKeysWithValues: Mirror(reflecting: propose).children.map { child in
            // The description of a Date drops fractions of a second.
            let value = (child.value as? Date).map { "\($0.timeIntervalSinceReferenceDate)" }
                ?? String(reflecting: child.value)
            return (child.label ?? "", value)
        })
    }

    private func expectSameProperties(
        _ actual: Propose,
        _ expected: Propose,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let actual = properties(of: actual)
        let expected = properties(of: expected)
        for (name, value) in expected {
            #expect(actual[name] == value, "\(name)", sourceLocation: sourceLocation)
        }
    }

    /// Timestamps are written rounded to milliseconds, which can put them just outside the run.
    private func freshTimestamp(_ timestamp: String?, since start: Date) throws -> String {
        let timestamp = try #require(timestamp)
        let date = try #require(ProposeAPIClient.iso8601Date(from: timestamp))
        #expect(date >= start.addingTimeInterval(-1) && date <= Date().addingTimeInterval(1))
        return timestamp
    }

    private func freshDate(_ date: Date, since start: Date) throws -> Date {
        #expect(date >= start && date <= Date())
        return date
    }
}
