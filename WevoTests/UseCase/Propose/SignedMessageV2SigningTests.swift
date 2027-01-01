//
//  SignedMessageV2SigningTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// The signatures that the app makes on v2 proposes, with real keys.
struct SignedMessageV2SigningTests {
    enum Action: String, CaseIterable {
        case sign = "signed", honor = "honored", part = "parted", dissolve = "dissolved"
    }

    private let vectors = SignedMessageV2Vectors.shared
    private let proposes = MockProposeRepository()

    private func perform(_ action: Action, on propose: Propose, with keychain: MockKeychainRepository) async throws {
        switch action {
        case .sign:
            try await SignProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
                .execute(propose: propose, identity: keychain.identity, serverURLs: [])
        case .honor:
            try await HonorProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
                .execute(propose: propose, identity: keychain.identity, serverURLs: [])
        case .part:
            try await PartProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
                .execute(propose: propose, identity: keychain.identity, serverURLs: [])
        case .dissolve:
            try await DissolveProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
                .execute(propose: propose, identity: keychain.identity, serverURLs: [])
        }
    }

    /// The propose in the state that the action needs.
    private func propose(for action: Action, _ vector: SignedMessageV2Vectors.ProposeVector? = nil) throws -> Propose {
        let isSigned = action == .honor || action == .part
        return try vectors.localPropose(vector, operations: isSigned ? [vectors.operations[0]] : [])
    }

    private func signature(_ action: Action, in propose: Propose, asCreator: Bool) -> (String?, String?) {
        switch (action, asCreator) {
        case (.sign, _): (propose.counterpartySignSignature, propose.counterpartySignTimestamp)
        case (.honor, true): (propose.creatorHonorSignature, propose.creatorHonorTimestamp)
        case (.honor, false): (propose.counterpartyHonorSignature, propose.counterpartyHonorTimestamp)
        case (.part, true): (propose.creatorPartSignature, propose.creatorPartTimestamp)
        case (.part, false): (propose.counterpartyPartSignature, propose.counterpartyPartTimestamp)
        case (.dissolve, true): (propose.creatorDissolveSignature, propose.creatorDissolveTimestamp)
        case (.dissolve, false): (propose.counterpartyDissolveSignature, propose.counterpartyDissolveTimestamp)
        }
    }

    /// Checked against the message built from the vector's own fields, not by the app's verifier.
    @Test(arguments: Action.allCases, [true, false])
    func testSignsTheV2Message(action: Action, asCreator: Bool) async throws {
        if action == .sign && asCreator { return }
        let key = vectors.keys[asCreator ? 0 : 1]
        let keychain = try MockKeychainRepository.holding(key)
        try await perform(action, on: propose(for: action), with: keychain)
        #expect(keychain.signMessageCalledWithIdentity?.rowID == keychain.identity.rowID)

        let updated = try #require(proposes.updatedPropose)
        let (signature, timestamp) = self.signature(action, in: updated, asCreator: asCreator)
        let message = try SignedMessageV2.operation(
            try #require(SignedMessage.Verb(rawValue: action.rawValue)),
            proposeID: try #require(UUID(uuidString: vectors.proposes[0].proposeId)),
            proposalHash: try #require(Data(hex: vectors.proposes[0].proposalHash)),
            signerPublicKey: key.publicKey,
            timestamp: try #require(timestamp)
        )
        let bytes = try #require(Data(base64Encoded: signature ?? ""))
        let publicKey = try #require(PublicKeyMaterial(key.publicKey))
        #expect(bytes.count == 3309)
        #expect(try publicKey.isValidSignature(bytes, for: message))
    }

    @Test(arguments: Action.allCases)
    func testSignsNothingIfTheCreatorDidNotSign(action: Action) async throws {
        var vector = vectors.proposes[0]
        vector.signature = vectors.operations[0].signature
        try await expectNothingSigned(action, on: propose(for: action, vector))
    }

    @Test(arguments: [Action.honor, .part])
    func testSignsNothingIfTheLocalStatusIsNotVerified(action: Action) async throws {
        var operation = vectors.operations[0]
        operation.signature = vectors.operations[1].signature
        try await expectNothingSigned(action, on: vectors.localPropose(operations: [operation]))
    }

    private func expectNothingSigned(_ action: Action, on propose: Propose) async throws {
        let keychain = try MockKeychainRepository.holding(vectors.keys[1])
        await #expect(throws: UnverifiedProposeError.self) { try await perform(action, on: propose, with: keychain) }
        #expect(keychain.signMessageCalledWithMessage == nil)
        #expect(proposes.updatedPropose == nil)
    }
}

nonisolated private extension Data {
    init?(hex: String) {
        let digits = Array(hex)
        let bytes = stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(digits[$0...($0 + 1)]), radix: 16) }
        guard bytes.count * 2 == digits.count else { return nil }
        self.init(bytes)
    }
}
