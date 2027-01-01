//
//  SignedMessageV2Tests.swift
//  WevoTests
//

import CryptoKit
import Foundation
import Testing
@testable import Wevo

/// Checks the v2 messages against the vectors shared with wevo-space. The layout is permanent once
/// released, so from then on a failure here means the code is wrong, not the vectors.
struct SignedMessageV2Tests {
    private let vectors = SignedMessageV2Vectors.shared

    private func isValid(_ signature: String, for message: Data, publicKey: String) throws -> Bool {
        let key = try MLDSA65.PublicKey(rawRepresentation: SignedMessageV2.key(publicKey).rawBytes)
        return key.isValidSignature(try #require(Data(base64Encoded: signature)), for: message)
    }

    /// If this fails, copy the new file to wevo-space too.
    @Test func testVectorFileIsPinned() {
        #expect(Data(SHA256.hash(data: SignedMessageV2Vectors.fileData)).hexString
            == "4677f7f67914fec2dd26db73d175ea9177e5b8c37bcc11f8e0e6393ce38d32b5")
    }

    // MARK: - Accepted vectors

    @Test func testVectorKeysComeFromTheirSeeds() throws {
        #expect(vectors.keys.count == 4)
        for key in vectors.keys {
            let seed = Data(repeating: try #require(UInt8(key.seed.prefix(2), radix: 16)), count: 32)
            try #require(seed.hexString == key.seed)
            let privateKey = try MLDSA65.PrivateKey(seedRepresentation: seed, publicKey: nil)
            #expect(try SignedMessageV2.key(key.publicKey).rawBytes == privateKey.publicKey.rawRepresentation)
        }
    }

    @Test func testProposedMatchesVectors() throws {
        #expect(vectors.proposes.map(\.counterpartyPublicKeys.count) == [1, 3])
        for vector in vectors.proposes {
            let message = try vector.signedMessage()
            #expect(message.hexString == vector.message)
            #expect(SignedMessageV2.proposalHash(ofProposed: message).hexString == vector.proposalHash)
            #expect(try isValid(vector.signature, for: message, publicKey: vector.creatorPublicKey))
        }
    }

    @Test func testOperationsMatchVectors() throws {
        #expect(Set(vectors.transitions.map(\.operation)) == ["signed", "honored", "parted", "dissolved"])
        for vector in vectors.transitions {
            let propose = try #require(vectors.proposes.first { $0.name == vector.propose })
            let message = try vector.signedMessage(for: propose)
            #expect(message.hexString == vector.message)
            #expect(try isValid(vector.signature, for: message, publicKey: vector.signerPublicKey))
        }
    }

    /// The three counterparties only test the sorting if every likely wrong order differs.
    @Test func testVectorCounterpartiesTellOrdersApart() throws {
        let sent = vectors.proposes[1].counterpartyPublicKeys
        let raw = try sent.sorted {
            try SignedMessageV2.key($0).rawBytes.lexicographicallyPrecedes(SignedMessageV2.key($1).rawBytes)
        }
        let signedBytes = try sent.sorted {
            try SignedMessageV2.key($0).rawBytes.map { Int8(bitPattern: $0) }
                .lexicographicallyPrecedes(SignedMessageV2.key($1).rawBytes.map { Int8(bitPattern: $0) })
        }
        #expect(Set([sent, raw, sent.sorted(), signedBytes]).count == 4)
    }

    // MARK: - Rejected vectors

    /// Whether the inputs pass every check a verifier makes before it looks at the signature.
    private func acceptsInput(_ propose: SignedMessageV2Vectors.ProposeVector) -> Bool {
        let keys = [propose.creatorPublicKey] + propose.counterpartyPublicKeys
        return (try? SignedMessageLayout(signatureVersion: propose.signatureVersion, participantPublicKeys: keys)) == .v2
            && (try? propose.signedMessage()) != nil
    }

    private func acceptsInput(
        _ transition: SignedMessageV2Vectors.Transition, for propose: SignedMessageV2Vectors.ProposeVector
    ) -> Bool {
        // Verifiers take the signer's key from the propose, so no other key gets this far.
        ([propose.creatorPublicKey] + propose.counterpartyPublicKeys).contains(transition.signerPublicKey)
            && (try? transition.signedMessage(for: propose)) != nil
    }

    @Test func testAcceptedVectorsPassTheChecks() {
        #expect(vectors.proposes.allSatisfy(acceptsInput))
        #expect(acceptsInput(vectors.transitions[0], for: vectors.proposes[0]))
    }

    @Test(arguments: SignedMessageV2Vectors.shared.rejectedProposes)
    func testRejectsInvalidPropose(vector: SignedMessageV2Vectors.RejectedPropose) throws {
        let propose = vector.applied(to: vectors.proposes[0])
        switch vector.rejectedBy {
        case .input:
            #expect(!acceptsInput(propose))
            #expect(try LenientV2.accepts(propose))
        case .signature:
            #expect(acceptsInput(propose))
            #expect(try !isValid(propose.signature, for: propose.signedMessage(), publicKey: propose.creatorPublicKey))
        }
    }

    @Test(arguments: SignedMessageV2Vectors.shared.rejectedTransitions)
    func testRejectsInvalidTransition(vector: SignedMessageV2Vectors.RejectedTransition) throws {
        let propose = vectors.proposes[0]
        let transition = vector.applied(to: vectors.transitions[0])
        switch vector.rejectedBy {
        case .input:
            #expect(!acceptsInput(transition, for: propose))
            #expect(try LenientV2.accepts(transition, for: propose))
        case .signature:
            #expect(acceptsInput(transition, for: propose))
            #expect(try !isValid(
                transition.signature, for: transition.signedMessage(for: propose), publicKey: transition.signerPublicKey
            ))
        }
    }

    @Test(arguments: SignedMessageV2Vectors.shared.rejectedTimes)
    func testRejectsInvalidTimes(vector: SignedMessageV2Vectors.RejectedTime) throws {
        var propose = vectors.proposes[0]
        propose.createdAt = vector.value
        propose.signature = vector.createdAtSignature
        #expect(throws: SignedMessageV2.InvalidInput.timestamp) { try propose.signedMessage() }
        #expect(try LenientV2.accepts(propose))

        var transition = vectors.transitions[0]
        transition.timestamp = vector.value
        transition.signature = vector.timestampSignature
        #expect(throws: SignedMessageV2.InvalidInput.timestamp) { try transition.signedMessage(for: vectors.proposes[0]) }
        #expect(try LenientV2.accepts(transition, for: vectors.proposes[0]))
    }

    // MARK: - Limits not in the vectors

    @Test(arguments: [(64, true), (65, false)])
    func testCounterpartyLimit(count: Int, accepted: Bool) {
        var propose = vectors.proposes[0]
        propose.counterpartyPublicKeys = (1...count).map {
            let raw = Data(repeating: UInt8($0), count: 1952)
            return #"{"alg":"ML-DSA-65","kty":"AKP","pub":"\#(raw.base64URLEncodedString())"}"#
        }
        #expect(((try? propose.signedMessage()) != nil) == accepted)
    }

    /// A suite does not choose its layout: `p256-v1` stays with v1, even if every key is of that suite.
    @Test func testRejectsP256Keys() {
        var propose = vectors.proposes[0]
        propose.creatorPublicKey = testKey("alice")
        #expect(throws: SignedMessageV2.InvalidInput.publicKey) { try propose.signedMessage() }
        propose.counterpartyPublicKeys = [testKey("bob")]
        #expect(throws: SignedMessageV2.InvalidInput.publicKey) { try propose.signedMessage() }

        var transition = vectors.transitions[0]
        transition.signerPublicKey = testKey("bob")
        #expect(throws: SignedMessageV2.InvalidInput.publicKey) { try transition.signedMessage(for: vectors.proposes[0]) }
    }

    @Test func testRejectsProposalHashOfAnotherLength() {
        #expect(throws: SignedMessageV2.InvalidInput.proposalHash) {
            try SignedMessageV2.operation(
                .signed, proposeID: UUID(), proposalHash: Data(count: 31),
                signerPublicKey: vectors.keys[0].publicKey, timestamp: "2026-12-30T00:00:00.000Z"
            )
        }
    }

    // MARK: - createdAt as a Date

    /// Every millisecond must survive string -> Date -> string, or a valid v2 record is rejected.
    @Test(arguments: [
        "1970-01-01T00:00:00", "2026-12-29T09:08:07", "2028-02-29T23:59:59", "2100-12-31T23:59:59", "9999-12-31T23:59:59"
    ])
    func testEveryMillisecondRoundTrips(second: String) {
        let failed = (0..<1000)
            .map { second + String(format: ".%03dZ", $0) }
            .filter { !SignedMessageV2.isValidTimestamp($0) }
        #expect(failed == [])
    }

    /// `Date()` is finer than a millisecond. What the creator signs must be what others get back
    /// from the string it sent.
    @Test func testDateFinerThanMillisecondRendersTheSameAfterParsing() {
        for step in 0..<10_000 {
            let date = Date(timeIntervalSince1970: 1_798_535_287 + Double(step) * 0.000_137)
            #expect(SignedMessageV2.isValidTimestamp(ProposeAPIClient.iso8601String(from: date)))
        }
    }

    @Test(arguments: ["10000-01-01T00:00:00.000Z", " 2026-12-29T09:08:07.006Z", "2026-12-29T09:08:07.006Zx", ""])
    func testRejectsTimesTheParserTolerates(string: String) {
        #expect(!SignedMessageV2.isValidTimestamp(string))
    }
}
