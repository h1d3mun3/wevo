//
//  SignedMessageV2Vectors.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// `signed-message-v2.json`, written by `scripts/signed-message-v2/generate.py`. wevo-space holds a
/// byte-for-byte copy.
nonisolated struct SignedMessageV2Vectors: Decodable {
    struct Key: Decodable {
        let seed: String
        let publicKey: String
    }

    struct ProposeVector: Decodable {
        let name: String
        var signatureVersion: Int
        var proposeId: String
        var contentHash: String
        var creatorPublicKey: String
        var counterpartyPublicKeys: [String]
        var createdAt: String
        let message: String
        let proposalHash: String
        var signature: String

        func signedMessage() throws -> Data {
            guard let id = UUID(uuidString: proposeId) else { throw InvalidProposeID() }
            return try SignedMessageV2.proposed(
                proposeID: id,
                contentHash: contentHash,
                creatorPublicKey: creatorPublicKey,
                counterpartyPublicKeys: counterpartyPublicKeys,
                createdAt: createdAt
            )
        }
    }

    struct Transition: Decodable {
        var operation: String
        let propose: String
        var signerPublicKey: String
        var timestamp: String
        let message: String
        var signature: String

        func signedMessage(for propose: ProposeVector) throws -> Data {
            guard let id = UUID(uuidString: propose.proposeId),
                  let verb = SignedMessage.Verb(rawValue: operation) else { throw InvalidProposeID() }
            return try SignedMessageV2.operation(
                verb,
                proposeID: id,
                proposalHash: SignedMessageV2.proposalHash(ofProposed: propose.signedMessage()),
                signerPublicKey: signerPublicKey,
                timestamp: timestamp
            )
        }
    }

    /// What must reject a case: a check of the inputs, or the signature.
    enum RejectedBy: String, Decodable {
        case input, signature
    }

    struct RejectedPropose: Decodable, CustomTestStringConvertible {
        struct Replacement: Decodable {
            let signatureVersion: Int?
            let proposeId: String?
            let contentHash: String?
            let creatorPublicKey: String?
            let counterpartyPublicKeys: [String]?
            let signature: String?
        }

        let name: String
        let rejectedBy: RejectedBy
        let replace: Replacement
        var testDescription: String { name }

        func applied(to valid: ProposeVector) -> ProposeVector {
            var propose = valid
            propose.signatureVersion = replace.signatureVersion ?? propose.signatureVersion
            propose.proposeId = replace.proposeId ?? propose.proposeId
            propose.contentHash = replace.contentHash ?? propose.contentHash
            propose.creatorPublicKey = replace.creatorPublicKey ?? propose.creatorPublicKey
            propose.counterpartyPublicKeys = replace.counterpartyPublicKeys ?? propose.counterpartyPublicKeys
            propose.signature = replace.signature ?? propose.signature
            return propose
        }
    }

    struct RejectedTransition: Decodable, CustomTestStringConvertible {
        struct Replacement: Decodable {
            let operation: String?
            let signerPublicKey: String?
            let signature: String?
        }

        let name: String
        let rejectedBy: RejectedBy
        let replace: Replacement
        var testDescription: String { name }

        func applied(to valid: Transition) -> Transition {
            var transition = valid
            transition.operation = replace.operation ?? transition.operation
            transition.signerPublicKey = replace.signerPublicKey ?? transition.signerPublicKey
            transition.signature = replace.signature ?? transition.signature
            return transition
        }
    }

    struct RejectedTime: Decodable, CustomTestStringConvertible {
        let name: String
        let value: String
        let createdAtSignature: String
        let timestampSignature: String
        var testDescription: String { name }
    }

    struct InvalidProposeID: Error {}

    let keys: [Key]
    let proposes: [ProposeVector]
    let transitions: [Transition]
    let rejectedProposes: [RejectedPropose]
    let rejectedTransitions: [RejectedTransition]
    let rejectedTimes: [RejectedTime]

    static let fileData: Data = {
        final class BundleToken {}
        let url = Bundle(for: BundleToken.self).url(forResource: "signed-message-v2", withExtension: "json")!
        return try! Data(contentsOf: url)
    }()

    static let shared = try! JSONDecoder().decode(SignedMessageV2Vectors.self, from: fileData)
}

nonisolated extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
