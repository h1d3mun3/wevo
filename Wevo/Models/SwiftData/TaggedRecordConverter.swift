//
//  TaggedRecordConverter.swift
//  Wevo
//

import Foundation

/// Converts between proposes and contacts and the models for suites other than P-256.
///
/// Whether a record is read-only is worked out here on every read, so a version that knows more
/// suites can use what this one could not (Decision 0009).
struct TaggedRecordConverter {

    // MARK: - Propose

    static func toModel(from propose: Propose, suiteID: SignatureSuiteID, spaceID: UUID) -> TaggedPropose {
        TaggedPropose(
            id: propose.id,
            suiteID: suiteID.rawValue,
            message: propose.message,
            payloadHash: propose.payloadHash,
            spaceID: spaceID,
            creatorPublicKey: propose.creatorPublicKey,
            creatorSignature: propose.creatorSignature,
            counterpartyPublicKey: propose.counterpartyPublicKey,
            counterpartySignSignature: propose.counterpartySignSignature,
            counterpartySignTimestamp: propose.counterpartySignTimestamp,
            counterpartyHonorSignature: propose.counterpartyHonorSignature,
            counterpartyHonorTimestamp: propose.counterpartyHonorTimestamp,
            counterpartyPartSignature: propose.counterpartyPartSignature,
            counterpartyPartTimestamp: propose.counterpartyPartTimestamp,
            creatorHonorSignature: propose.creatorHonorSignature,
            creatorHonorTimestamp: propose.creatorHonorTimestamp,
            creatorPartSignature: propose.creatorPartSignature,
            creatorPartTimestamp: propose.creatorPartTimestamp,
            creatorDissolveSignature: propose.creatorDissolveSignature,
            creatorDissolveTimestamp: propose.creatorDissolveTimestamp,
            counterpartyDissolveSignature: propose.counterpartyDissolveSignature,
            counterpartyDissolveTimestamp: propose.counterpartyDissolveTimestamp,
            signatureVersion: propose.signatureVersion,
            createdAt: propose.createdAt,
            updatedAt: propose.updatedAt
        )
    }

    static func toEntity(from model: TaggedPropose) -> Propose {
        Propose(
            id: model.id,
            spaceID: model.spaceID,
            message: model.message,
            payloadHash: model.payloadHash,
            creatorPublicKey: model.creatorPublicKey,
            creatorSignature: model.creatorSignature,
            counterpartyPublicKey: model.counterpartyPublicKey,
            counterpartySignSignature: model.counterpartySignSignature,
            counterpartySignTimestamp: model.counterpartySignTimestamp,
            counterpartyHonorSignature: model.counterpartyHonorSignature,
            counterpartyHonorTimestamp: model.counterpartyHonorTimestamp,
            counterpartyPartSignature: model.counterpartyPartSignature,
            counterpartyPartTimestamp: model.counterpartyPartTimestamp,
            creatorHonorSignature: model.creatorHonorSignature,
            creatorHonorTimestamp: model.creatorHonorTimestamp,
            creatorPartSignature: model.creatorPartSignature,
            creatorPartTimestamp: model.creatorPartTimestamp,
            creatorDissolveSignature: model.creatorDissolveSignature,
            creatorDissolveTimestamp: model.creatorDissolveTimestamp,
            counterpartyDissolveSignature: model.counterpartyDissolveSignature,
            counterpartyDissolveTimestamp: model.counterpartyDissolveTimestamp,
            signatureVersion: model.signatureVersion,
            createdAt: model.createdAt,
            updatedAt: model.updatedAt,
            isReadOnly: isReadOnly(model),
            isTagged: true
        )
    }

    private static func isReadOnly(_ model: TaggedPropose) -> Bool {
        let keys = [model.creatorPublicKey, model.counterpartyPublicKey]
        guard SignatureSuiteID(tag: model.suiteID, publicKeys: keys) != nil,
              let layout = try? SignedMessageLayout(signatureVersion: model.signatureVersion, participantPublicKeys: keys),
              layout == .v2 else { return true }
        return model.payloadHash != model.message.sha256HashedString
    }

    /// Updates what can change after a propose is created: its later signatures. The rest is what
    /// the signatures cover.
    static func updateModel(_ model: TaggedPropose, with propose: Propose) {
        model.counterpartySignSignature = propose.counterpartySignSignature
        model.counterpartySignTimestamp = propose.counterpartySignTimestamp
        model.counterpartyHonorSignature = propose.counterpartyHonorSignature
        model.counterpartyHonorTimestamp = propose.counterpartyHonorTimestamp
        model.counterpartyPartSignature = propose.counterpartyPartSignature
        model.counterpartyPartTimestamp = propose.counterpartyPartTimestamp
        model.creatorHonorSignature = propose.creatorHonorSignature
        model.creatorHonorTimestamp = propose.creatorHonorTimestamp
        model.creatorPartSignature = propose.creatorPartSignature
        model.creatorPartTimestamp = propose.creatorPartTimestamp
        model.creatorDissolveSignature = propose.creatorDissolveSignature
        model.creatorDissolveTimestamp = propose.creatorDissolveTimestamp
        model.counterpartyDissolveSignature = propose.counterpartyDissolveSignature
        model.counterpartyDissolveTimestamp = propose.counterpartyDissolveTimestamp
        model.updatedAt = Date()
    }

    // MARK: - Contact

    static func toModel(from contact: Contact, suiteID: SignatureSuiteID) -> TaggedContact {
        TaggedContact(
            id: contact.id,
            suiteID: suiteID.rawValue,
            nickname: contact.nickname,
            publicKey: contact.publicKey,
            createdAt: contact.createdAt
        )
    }

    static func toEntity(from model: TaggedContact) -> Contact {
        Contact(
            id: model.id,
            nickname: model.nickname,
            publicKey: model.publicKey,
            createdAt: model.createdAt,
            isReadOnly: SignatureSuiteID(tag: model.suiteID, publicKeys: [model.publicKey]) == nil,
            isTagged: true
        )
    }
}
