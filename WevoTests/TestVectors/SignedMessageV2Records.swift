//
//  SignedMessageV2Records.swift
//  WevoTests
//

import Foundation
@testable import Wevo

/// The vectors for one counterparty as the records that the app works with.
extension SignedMessageV2Vectors {
    /// What the first vector's `contentHash` is the hash of.
    static let message = "Return the book by Friday"

    /// The operations on the first propose: signed and honored by the counterparty, then parted and
    /// dissolved by the creator.
    var operations: [Transition] { transitions.filter { $0.propose == proposes[0].name } }

    func localPropose(_ vector: ProposeVector? = nil, operations: [Transition] = []) throws -> Propose {
        let vector = vector ?? proposes[0]
        let createdAt = ProposeAPIClient.iso8601Date(from: vector.createdAt) ?? .distantPast
        var propose = Propose(
            id: UUID(uuidString: vector.proposeId) ?? UUID(), spaceID: UUID(), message: Self.message,
            payloadHash: vector.contentHash,
            creatorPublicKey: vector.creatorPublicKey, creatorSignature: vector.signature,
            counterpartyPublicKey: vector.counterpartyPublicKeys.first ?? "",
            signatureVersion: vector.signatureVersion, createdAt: createdAt, updatedAt: createdAt
        )
        for item in operations {
            let isCreator = item.signerPublicKey == vector.creatorPublicKey
            switch (item.operation, isCreator) {
            case ("signed", false):
                (propose.counterpartySignSignature, propose.counterpartySignTimestamp) = (item.signature, item.timestamp)
            case ("honored", false):
                (propose.counterpartyHonorSignature, propose.counterpartyHonorTimestamp) = (item.signature, item.timestamp)
            case ("parted", true):
                (propose.creatorPartSignature, propose.creatorPartTimestamp) = (item.signature, item.timestamp)
            case ("dissolved", true):
                (propose.creatorDissolveSignature, propose.creatorDissolveTimestamp) = (item.signature, item.timestamp)
            default:
                throw InvalidProposeID()
            }
        }
        return propose
    }

    /// The same record as a server returns it.
    func serverPropose(
        _ vector: ProposeVector? = nil, operations: [Transition] = [], status: ProposeStatus = .proposed
    ) throws -> HashedPropose {
        let propose = try localPropose(vector, operations: operations)
        return HashedPropose(
            id: propose.id, contentHash: propose.payloadHash,
            creatorPublicKey: propose.creatorPublicKey, creatorSignature: propose.creatorSignature,
            counterparties: [ProposeCounterparty(
                publicKey: propose.counterpartyPublicKey,
                signSignature: propose.counterpartySignSignature, signTimestamp: propose.counterpartySignTimestamp,
                honorSignature: propose.counterpartyHonorSignature, honorTimestamp: propose.counterpartyHonorTimestamp
            )],
            partCreatorSignature: propose.creatorPartSignature, partCreatorTimestamp: propose.creatorPartTimestamp,
            creatorDissolveSignature: propose.creatorDissolveSignature,
            creatorDissolveTimestamp: propose.creatorDissolveTimestamp,
            status: status, signatureVersion: propose.signatureVersion,
            createdAt: propose.createdAt, updatedAt: propose.updatedAt
        )
    }
}
