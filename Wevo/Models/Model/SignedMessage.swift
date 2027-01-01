//
//  SignedMessage.swift
//  Wevo
//

import Foundation

/// The v1 messages that Propose signatures are computed over, as the UTF-8 bytes of a string. Every
/// signer and verifier builds them here.
///
/// v1 is frozen: stored signatures must keep verifying and wevo-space builds the same ones,
/// so the output must not change by a single byte (Decisions 0001 and 0008).
nonisolated enum SignedMessage {
    /// The operations that follow creation. The raw value is the message prefix.
    enum Verb: String {
        case signed, honored, parted, dissolved
    }

    /// `"proposed." + proposeId + contentHash + creatorPublicKey + counterpartyPublicKeys (sorted and joined) + createdAt`
    static func proposed(
        proposeID: UUID,
        contentHash: String,
        creatorPublicKey: String,
        counterpartyPublicKeys: [String],
        createdAt: Date
    ) -> Data {
        let string = "proposed."
            + proposeID.uuidString
            + contentHash
            + creatorPublicKey
            + counterpartyPublicKeys.sorted().joined()
            + ProposeAPIClient.iso8601String(from: createdAt)
        return Data(string.utf8)
    }

    /// `verb + "." + proposeId + contentHash + signerPublicKey + timestamp`
    ///
    /// `timestamp` is embedded exactly as given, so a verifier must pass the stored string.
    static func operation(
        _ verb: Verb,
        proposeID: UUID,
        contentHash: String,
        signerPublicKey: String,
        timestamp: String
    ) -> Data {
        Data((verb.rawValue + "." + proposeID.uuidString + contentHash + signerPublicKey + timestamp).utf8)
    }
}
