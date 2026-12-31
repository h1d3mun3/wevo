//
//  ProposalHash.swift
//  Wevo
//

import Foundation

extension Propose {
    /// The hash that identifies a v2 propose.
    var proposalHash: Data {
        get throws {
            SignedMessageV2.proposalHash(ofProposed: try SignedMessageV2.proposed(
                proposeID: id,
                contentHash: payloadHash,
                creatorPublicKey: creatorPublicKey,
                counterpartyPublicKeys: [counterpartyPublicKey],
                createdAt: ProposeAPIClient.iso8601String(from: createdAt)
            ))
        }
    }

    /// Whether an imported propose with the same ID is the same agreement as this one.
    func isSamePropose(as other: Propose) -> Bool {
        guard signatureVersion == other.signatureVersion, let layout = try? signedMessageLayout else { return false }
        switch layout {
        case .v1:
            return creatorPublicKey == other.creatorPublicKey
                && counterpartyPublicKey == other.counterpartyPublicKey
                && payloadHash == other.payloadHash
        case .v2:
            guard let hash = try? proposalHash, let otherHash = try? other.proposalHash else { return false }
            return hash == otherHash
        }
    }

    /// Whether a server's record is the same agreement as this one.
    ///
    /// For v1 the record's version must be 1 and fit its own participants' keys. The keys and content
    /// hash are not compared: its signatures are checked against this propose's own.
    func isSamePropose(as serverPropose: HashedPropose) -> Bool {
        guard signatureVersion == serverPropose.signatureVersion, let layout = try? signedMessageLayout else { return false }
        switch layout {
        case .v1:
            let serverKeys = [serverPropose.creatorPublicKey] + serverPropose.counterparties.map(\.publicKey)
            return (try? SignedMessageLayout(signatureVersion: serverPropose.signatureVersion, participantPublicKeys: serverKeys)) != nil
        case .v2:
            guard let hash = try? proposalHash, let otherHash = try? serverPropose.proposalHash else { return false }
            return hash == otherHash
        }
    }
}

extension HashedPropose {
    /// The hash that identifies a v2 propose.
    var proposalHash: Data {
        get throws {
            SignedMessageV2.proposalHash(ofProposed: try SignedMessageV2.proposed(
                proposeID: id,
                contentHash: contentHash,
                creatorPublicKey: creatorPublicKey,
                counterpartyPublicKeys: counterparties.map(\.publicKey),
                createdAt: ProposeAPIClient.iso8601String(from: createdAt)
            ))
        }
    }
}
