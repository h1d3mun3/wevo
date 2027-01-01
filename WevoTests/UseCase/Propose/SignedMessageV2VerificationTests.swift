//
//  SignedMessageV2VerificationTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// Every place that verifies signatures, with the signatures of the vectors shared with wevo-space.
struct SignedMessageV2VerificationTests {
    nonisolated private static let shared = SignedMessageV2Vectors.shared
    private let vectors = SignedMessageV2Vectors.shared
    /// Verifying does not use the Keychain itself.
    private let keychain = KeychainRepositoryImpl()
    private let proposes = MockProposeRepository()

    private func importPropose(_ propose: Propose) throws {
        try ImportProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: keychain)
            .execute(propose: propose, spaceID: UUID())
    }

    private func merge(_ server: HashedPropose, into local: Propose) throws {
        proposes.fetchByIDResult = local
        try MergeServerSignaturesIntoLocalProposeUseCaseImpl(proposeRepository: proposes, keychainRepository: keychain)
            .execute(propose: local, serverPropose: server)
    }

    private func check(_ server: HashedPropose, against local: Propose, as key: String) async throws -> ProposeServerCheckResult {
        let client = MockProposeAPIClient()
        client.getProposeResult = server
        return try await CheckProposeServerStatusUseCaseImpl(keychainRepository: keychain, apiClient: client)
            .execute(propose: local, serverURLs: ["https://example.com"], myPublicKey: key)
    }

    // MARK: - Import

    @Test func testImportsValidPropose() throws {
        let propose = try vectors.localPropose(operations: vectors.operations)
        try importPropose(propose)
        #expect(proposes.createdPropose?.id == propose.id)
        #expect(proposes.createdPropose?.creatorDissolveSignature == propose.creatorDissolveSignature)
    }

    /// The ones that fit in a propose with one counterparty and an ID that is a UUID.
    nonisolated private static let rejectedProposes = shared.rejectedProposes.filter {
        let propose = $0.applied(to: shared.proposes[0])
        return propose.counterpartyPublicKeys.count == 1 && UUID(uuidString: propose.proposeId) != nil
    }

    @Test(arguments: rejectedProposes)
    func testImportRejectsInvalidPropose(vector: SignedMessageV2Vectors.RejectedPropose) throws {
        let propose = try vectors.localPropose(vector.applied(to: vectors.proposes[0]))
        #expect(throws: (any Error).self) { try importPropose(propose) }
        #expect(proposes.createdPropose == nil)
    }

    @Test func testImportRejectsAV2ProposeThatSaysItIsV1() throws {
        var vector = vectors.proposes[0]
        vector.signatureVersion = 1
        #expect(throws: SignedMessageLayout.Unsupported.versionDoesNotFitKeys) {
            try importPropose(vectors.localPropose(vector))
        }
    }

    /// The signer is not part of a file, so the cases with another signer key do not apply.
    nonisolated private static let rejectedTransitions = shared.rejectedTransitions.filter {
        $0.replace.signerPublicKey == nil
    }

    @Test(arguments: rejectedTransitions)
    func testImportAndMergeRejectInvalidOperation(vector: SignedMessageV2Vectors.RejectedTransition) throws {
        let operation = vector.applied(to: vectors.transitions[0])
        try expectRejected(operation)
    }

    @Test(arguments: shared.rejectedTimes)
    func testImportAndMergeRejectInvalidTimestamp(vector: SignedMessageV2Vectors.RejectedTime) throws {
        var operation = vectors.transitions[0]
        operation.timestamp = vector.value
        operation.signature = vector.timestampSignature
        try expectRejected(operation)
    }

    private func expectRejected(_ operation: SignedMessageV2Vectors.Transition) throws {
        let received = try vectors.localPropose(operations: [operation])
        #expect(throws: ImportProposeUseCaseError.invalidSignature) { try importPropose(received) }
        #expect(proposes.createdPropose == nil)
        #expect(received.verifiedLocalStatus(verify: keychain.isValidSignature) == .proposed)

        try merge(vectors.serverPropose(operations: [operation]), into: vectors.localPropose())
        #expect(proposes.updatedPropose?.localStatus == .proposed)
    }

    @Test func testImportSaysWhyParticipantsDoNotFit() throws {
        var vector = vectors.proposes[0]
        vector.counterpartyPublicKeys = [testKey("bob")]
        #expect(throws: SignedMessageLayout.Unsupported.mixedSuites) { try importPropose(vectors.localPropose(vector)) }
        vector.counterpartyPublicKeys = [vector.creatorPublicKey]
        #expect(throws: SignedMessageLayout.Unsupported.creatorIsCounterparty) {
            try importPropose(vectors.localPropose(vector))
        }
    }

    @Test func testImportAddsToTheStoredPropose() throws {
        proposes.fetchByIDResult = try vectors.localPropose()
        try importPropose(vectors.localPropose(operations: [vectors.operations[0]]))
        #expect(proposes.createdPropose == nil)
        #expect(proposes.updatedPropose?.localStatus == .signed)
    }

    /// Otherwise the stored signature could no longer be verified.
    @Test func testImportIgnoresATimestampWithoutItsSignature() throws {
        let stored = try vectors.localPropose(operations: vectors.operations)
        proposes.fetchByIDResult = stored
        var file = try vectors.localPropose()
        file.counterpartySignTimestamp = "2026-12-30T00:00:00.001Z"
        file.creatorDissolveTimestamp = "2026-12-30T00:00:00.001Z"
        try importPropose(file)

        let merged = try #require(proposes.updatedPropose)
        #expect(merged.counterpartySignTimestamp == stored.counterpartySignTimestamp)
        #expect(merged.creatorDissolveTimestamp == stored.creatorDissolveTimestamp)
        #expect(merged.verifiedLocalStatus(verify: keychain.isValidSignature) == .dissolved)
    }

    // MARK: - Merge

    @Test func testMergeAdoptsValidSignatures() throws {
        try merge(vectors.serverPropose(operations: vectors.operations), into: vectors.localPropose())
        let merged = try #require(proposes.updatedPropose)
        #expect(merged.counterpartySignSignature == vectors.operations[0].signature)
        #expect(merged.counterpartyHonorSignature == vectors.operations[1].signature)
        #expect(merged.creatorPartSignature == vectors.operations[2].signature)
        #expect(merged.creatorDissolveSignature == vectors.operations[3].signature)
    }

    @Test func testMergeRejectsAnotherPropose() throws {
        var vector = vectors.proposes[0]
        vector.createdAt = "2026-12-29T09:08:07.007Z"
        #expect(throws: MergeServerSignaturesIntoLocalProposeUseCaseError.conflictingProposeIdentity) {
            try merge(vectors.serverPropose(vector, operations: vectors.operations), into: vectors.localPropose())
        }
        #expect(proposes.updatedPropose == nil)
    }

    /// The signatures would be valid, but what they are added to is not.
    @Test func testNothingIsAddedToAProposeThatItsCreatorDidNotSign() async throws {
        var vector = vectors.proposes[0]
        vector.signature = vectors.operations[0].signature
        let local = try vectors.localPropose(vector)
        let server = try vectors.serverPropose(operations: vectors.operations, status: .dissolved)
        #expect(throws: UnverifiedProposeError.self) { try merge(server, into: local) }
        proposes.fetchByIDResult = local
        #expect(throws: UnverifiedProposeError.self) {
            try importPropose(vectors.localPropose(operations: vectors.operations))
        }
        #expect(proposes.updatedPropose == nil)
        #expect(try await check(server, against: local, as: vector.creatorPublicKey).pendingServerUpdate == nil)
    }

    // MARK: - Status

    @Test func testStatusCheckOffersValidSignatures() async throws {
        let local = try vectors.localPropose()
        let signed = try vectors.serverPropose(operations: [vectors.operations[0]])
        #expect(try await check(signed, against: local, as: local.creatorPublicKey).pendingServerUpdate != nil)

        let all = try vectors.serverPropose(operations: vectors.operations)
        #expect(try await check(all, against: local, as: local.counterpartyPublicKey).myHonorSigned)
        #expect(try await check(all, against: local, as: local.creatorPublicKey).myPartSigned)
        #expect(try await !check(all, against: local, as: local.creatorPublicKey).myHonorSigned)
    }

    @Test func testVerifiedStatus() throws {
        let expected: [ProposeStatus] = [.proposed, .signed, .signed, .parted, .dissolved]
        for (count, status) in expected.enumerated() {
            let propose = try vectors.localPropose(operations: Array(vectors.operations.prefix(count)))
            #expect(propose.verifiedLocalStatus(verify: keychain.isValidSignature) == status)
        }
    }

    @Test func testVerifiedStatusNeedsTheCreatorsSignature() throws {
        var vector = vectors.proposes[0]
        vector.signature = vectors.operations[0].signature
        let propose = try vectors.localPropose(vector, operations: vectors.operations)
        #expect(propose.verifiedLocalStatus(verify: keychain.isValidSignature) == .proposed)
    }

    // MARK: - Which stored propose

    /// Sync can bring together one ID that two devices used for different kinds.
    @Test func testImportAndMergeUseTheProposeOfTheSameKind() throws {
        let id = try #require(UUID(uuidString: vectors.proposes[0].proposeId))
        let p256 = MockProposeRepository(), tagged = MockProposeRepository()
        p256.fetchByIDResult = Propose(
            id: id, spaceID: UUID(), message: "other", creatorPublicKey: testKey("alice"), creatorSignature: "sig",
            counterpartyPublicKey: testKey("bob"), createdAt: .now, updatedAt: .now
        )
        let stored = try vectors.localPropose()
        let local = Propose(
            id: id, spaceID: UUID(), message: stored.message, creatorPublicKey: stored.creatorPublicKey,
            creatorSignature: stored.creatorSignature, counterpartyPublicKey: stored.counterpartyPublicKey,
            signatureVersion: 2, createdAt: stored.createdAt, updatedAt: stored.updatedAt, isTagged: true
        )
        tagged.fetchByIDResult = local
        let both = RoutingProposeRepository(p256: p256, tagged: tagged)
        let received = try vectors.localPropose(operations: [vectors.operations[0]])

        try ImportProposeUseCaseImpl(proposeRepository: both, keychainRepository: keychain)
            .execute(propose: received, spaceID: UUID())
        #expect(tagged.updatedPropose?.localStatus == .signed)

        tagged.updatedPropose = nil
        try MergeServerSignaturesIntoLocalProposeUseCaseImpl(proposeRepository: both, keychainRepository: keychain)
            .execute(propose: local, serverPropose: vectors.serverPropose(operations: [vectors.operations[0]]))
        #expect(tagged.updatedPropose?.localStatus == .signed)
        #expect(p256.updatedPropose == nil)

        // Only the P-256 one is stored: the received one must not be added to it, nor beside it.
        tagged.fetchByIDResult = nil
        #expect(throws: ImportProposeUseCaseError.conflictingProposeIdentity) {
            try ImportProposeUseCaseImpl(proposeRepository: both, keychainRepository: keychain)
                .execute(propose: received, spaceID: UUID())
        }
        #expect(p256.updatedPropose == nil)
        #expect(tagged.createdPropose == nil)
    }
}
