//
//  ProposeMessages.swift
//  Wevo
//

import Foundation

/// The messages that the signatures of one propose cover, in the layout that its `signatureVersion`
/// names and never in another one (Decisions 0005 and 0008).
struct ProposeMessages {
    private enum Layout {
        case v1
        /// The `proposed` message, and the hash of it that every other message contains.
        case v2(proposed: Data, proposalHash: Data)
    }

    private let layout: Layout
    private let proposeID: UUID
    private let contentHash: String
    private let creatorPublicKey: String
    private let counterpartyPublicKey: String
    private let createdAt: Date

    /// Throws if the version does not fit the participants' keys.
    init(
        signatureVersion: Int, proposeID: UUID, contentHash: String,
        creatorPublicKey: String, counterpartyPublicKey: String, createdAt: Date
    ) throws {
        self.proposeID = proposeID
        self.contentHash = contentHash
        self.creatorPublicKey = creatorPublicKey
        self.counterpartyPublicKey = counterpartyPublicKey
        self.createdAt = createdAt
        switch try SignedMessageLayout(
            signatureVersion: signatureVersion, participantPublicKeys: [creatorPublicKey, counterpartyPublicKey]
        ) {
        case .v1:
            layout = .v1
        case .v2:
            let proposed = try SignedMessageV2.proposed(
                proposeID: proposeID,
                contentHash: contentHash,
                creatorPublicKey: creatorPublicKey,
                counterpartyPublicKeys: [counterpartyPublicKey],
                createdAt: ProposeAPIClient.iso8601String(from: createdAt)
            )
            layout = .v2(proposed: proposed, proposalHash: SignedMessageV2.proposalHash(ofProposed: proposed))
        }
    }

    init(_ propose: Propose) throws {
        guard !propose.isReadOnly else { throw ReadOnlyRecordError.cannotVerify }
        try self.init(
            signatureVersion: propose.signatureVersion,
            proposeID: propose.id,
            contentHash: propose.payloadHash,
            creatorPublicKey: propose.creatorPublicKey,
            counterpartyPublicKey: propose.counterpartyPublicKey,
            createdAt: propose.createdAt
        )
    }

    /// For adding signatures to a stored propose. Throws if it is a v2 one that its creator did not
    /// sign. Signatures of v1 proposes are not checked here, as before.
    init(addingTo propose: Propose, verify: SignatureCheck) throws {
        try self.init(propose)
        guard isSigned(byCreatorOf: propose, verify: verify) else { throw UnverifiedProposeError() }
    }

    /// For the user's own signature, which cannot be taken back. Throws also if the local status rests
    /// on a v2 signature that is not valid: the user would answer something that never happened.
    init(signing propose: Propose, verify: SignatureCheck) throws {
        try self.init(addingTo: propose, verify: verify)
        guard case .v2 = layout else { return }
        guard propose.verifiedLocalStatus(verify: verify) == propose.localStatus else { throw UnverifiedProposeError() }
    }

    /// Always true for v1.
    func isSigned(byCreatorOf propose: Propose, verify: SignatureCheck) -> Bool {
        guard case .v2(let proposed, _) = layout else { return true }
        return verify(propose.creatorSignature, proposed, creatorPublicKey)
    }

    /// What the creator signs.
    var proposed: Data {
        switch layout {
        case .v1:
            SignedMessage.proposed(
                proposeID: proposeID,
                contentHash: contentHash,
                creatorPublicKey: creatorPublicKey,
                counterpartyPublicKeys: [counterpartyPublicKey],
                createdAt: createdAt
            )
        case .v2(let proposed, _):
            proposed
        }
    }

    /// `timestamp` is the string as stored or received. Throws if v2 does not allow its form.
    func operation(_ verb: SignedMessage.Verb, signerPublicKey: String, timestamp: String) throws -> Data {
        switch layout {
        case .v1:
            SignedMessage.operation(
                verb,
                proposeID: proposeID,
                contentHash: contentHash,
                signerPublicKey: signerPublicKey,
                timestamp: timestamp
            )
        case .v2(_, let proposalHash):
            try SignedMessageV2.operation(
                verb,
                proposeID: proposeID,
                proposalHash: proposalHash,
                signerPublicKey: signerPublicKey,
                timestamp: timestamp
            )
        }
    }
}

/// Whether a signature is valid for a message and a public key.
typealias SignatureCheck = (_ signature: String, _ message: Data, _ publicKey: String) -> Bool

extension KeychainRepository {
    /// Anything that cannot be checked counts as invalid.
    func isValidSignature(_ signature: String, for message: Data, publicKey: String) -> Bool {
        (try? verifySignature(signature, for: message, withPublicKeyString: publicKey)) == true
    }
}

struct UnverifiedProposeError: LocalizedError {
    var errorDescription: String? {
        "A signature of this Propose could not be verified, so it was not changed."
    }
}
