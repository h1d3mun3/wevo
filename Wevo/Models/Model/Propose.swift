//
//  Propose.swift
//  Wevo
//
//  Created by hidemune on 3/6/26.
//

import Foundation

/// Propose model for local storage
/// Holds both the original message and the hashed message
/// Status is derived as a computed property from the presence of local signatures (the server's status field is a reference value only)
///
/// Only what is added after creation can be changed: the later signatures and `updatedAt`. Change a
/// copy instead of building a new one, which would lose `payloadHash`, `isReadOnly` and `isTagged`.
struct Propose: Codable, Identifiable {
    let id: UUID
    let spaceID: UUID
    let message: String            // Original message (local only)
    let payloadHash: String        // SHA256 hash (sent as contentHash to API)
    let createdAt: Date
    var updatedAt: Date

    // MARK: - Participants (1:1 PoC)

    /// Public key of the user who created the Propose (JWK format)
    let creatorPublicKey: String

    /// Signature attached by the Creator at creation time (Base64 DER)
    let creatorSignature: String

    /// Counterparty's public key (JWK format)
    let counterpartyPublicKey: String

    /// Counterparty's signature (nil means not yet signed)
    var counterpartySignSignature: String?

    /// Timestamp used in the Counterparty's sign message (ISO8601, nil means not yet signed)
    var counterpartySignTimestamp: String?

    /// Counterparty's honor signature (nil = not yet executed)
    var counterpartyHonorSignature: String?

    /// Timestamp used in the Counterparty's honor message (ISO8601, nil = not yet executed)
    var counterpartyHonorTimestamp: String?

    /// Counterparty's part signature (nil = not yet executed)
    var counterpartyPartSignature: String?

    /// Timestamp used in the Counterparty's part message (ISO8601, nil = not yet executed)
    var counterpartyPartTimestamp: String?

    /// Creator's honor signature (nil = not yet executed)
    var creatorHonorSignature: String?

    /// Timestamp used in the Creator's honor message (ISO8601, nil = not yet executed)
    var creatorHonorTimestamp: String?

    /// Creator's part signature (nil = not yet executed)
    var creatorPartSignature: String?

    /// Timestamp used in the Creator's part message (ISO8601, nil = not yet executed)
    var creatorPartTimestamp: String?

    /// Creator's dissolve signature (nil = not dissolved by creator)
    var creatorDissolveSignature: String?

    /// Timestamp used in the Creator's dissolve message (ISO8601, nil = not dissolved by creator)
    var creatorDissolveTimestamp: String?

    /// Counterparty's dissolve signature (nil = not dissolved by counterparty)
    var counterpartyDissolveSignature: String?

    /// Timestamp used in the Counterparty's dissolve message (ISO8601, nil = not dissolved by counterparty)
    var counterpartyDissolveTimestamp: String?

    /// Signature scheme version applied to all signatures on this Propose
    /// v1: all operations include a "proposed."/"signed."/"honored."/"parted."/"dissolved." prefix
    ///     and embed the signer's public key in the signed message
    let signatureVersion: Int

    /// Whether this version cannot verify the propose, so that it can only be shown and deleted
    /// (Decision 0009). About this device only, so it is not part of an exported file.
    private(set) var isReadOnly = false

    /// Whether it is stored with those of suites other than P-256 (Decision 0009). An ID alone does
    /// not tell the two apart when two devices used the same one. Not part of a file either.
    private(set) var isTagged = false

    private enum CodingKeys: String, CodingKey {
        case id, spaceID, message, payloadHash, createdAt, updatedAt
        case creatorPublicKey, creatorSignature, counterpartyPublicKey
        case counterpartySignSignature, counterpartySignTimestamp
        case counterpartyHonorSignature, counterpartyHonorTimestamp
        case counterpartyPartSignature, counterpartyPartTimestamp
        case creatorHonorSignature, creatorHonorTimestamp
        case creatorPartSignature, creatorPartTimestamp
        case creatorDissolveSignature, creatorDissolveTimestamp
        case counterpartyDissolveSignature, counterpartyDissolveTimestamp
        case signatureVersion
    }

    // MARK: - Participants

    /// All public keys recorded in this Propose
    /// Extend this list when 1:n support is added
    var allParticipantPublicKeys: [String] {
        [creatorPublicKey, counterpartyPublicKey]
    }

    // MARK: - Local Status (computed property)

    /// Status derived from the presence of local signatures and finalized server status
    /// The status field received from the server is a reference value only; use this instead
    var localStatus: ProposeStatus {
        if creatorDissolveSignature != nil || counterpartyDissolveSignature != nil { return .dissolved }
        if creatorHonorSignature != nil && counterpartyHonorSignature != nil { return .honored }
        if creatorPartSignature != nil || counterpartyPartSignature != nil { return .parted }
        if counterpartySignSignature != nil { return .signed }
        return .proposed
    }

    /// Same precedence as `localStatus`, but a signature only counts once `verify` confirms it is
    /// cryptographically valid for the participant key that should have produced it. This is the
    /// value to render in trust-bearing UI: `localStatus` trusts the mere *presence* of a signature
    /// field, which is safe only as long as every write path verified before persisting — this
    /// re-checks at the display boundary so a present-but-invalid signature (e.g. one that reached
    /// the shared app-group / CloudKit-synced store out of band) never shows as a trusted state.
    ///
    /// `verify` receives `(signature, signedMessage, signerPublicKey)` and returns validity; the
    /// messages come from `SignedMessage`, as in the import/merge/server-status verifiers.
    func verifiedLocalStatus(verify: (_ signature: String, _ message: String, _ publicKey: String) -> Bool) -> ProposeStatus {
        // No signature can be confirmed in a layout this build cannot check.
        guard (try? requireV1Layout()) != nil else { return .proposed }

        func valid(_ sig: String?, _ ts: String?, _ verb: SignedMessage.Verb, _ key: String) -> Bool {
            guard let sig, let ts else { return false }
            let message = SignedMessage.operation(
                verb,
                proposeID: id,
                contentHash: payloadHash,
                signerPublicKey: key,
                timestamp: ts
            )
            return verify(sig, message, key)
        }

        if valid(creatorDissolveSignature, creatorDissolveTimestamp, .dissolved, creatorPublicKey)
            || valid(counterpartyDissolveSignature, counterpartyDissolveTimestamp, .dissolved, counterpartyPublicKey) {
            return .dissolved
        }
        if valid(creatorHonorSignature, creatorHonorTimestamp, .honored, creatorPublicKey)
            && valid(counterpartyHonorSignature, counterpartyHonorTimestamp, .honored, counterpartyPublicKey) {
            return .honored
        }
        if valid(creatorPartSignature, creatorPartTimestamp, .parted, creatorPublicKey)
            || valid(counterpartyPartSignature, counterpartyPartTimestamp, .parted, counterpartyPublicKey) {
            return .parted
        }
        if valid(counterpartySignSignature, counterpartySignTimestamp, .signed, counterpartyPublicKey) {
            return .signed
        }
        return .proposed
    }

    /// `payloadHash` is computed from the message unless it is given. Give it only for a record whose
    /// stored hash must be kept as it is.
    init(
        id: UUID,
        spaceID: UUID,
        message: String,
        payloadHash: String? = nil,
        creatorPublicKey: String,
        creatorSignature: String,
        counterpartyPublicKey: String,
        counterpartySignSignature: String? = nil,
        counterpartySignTimestamp: String? = nil,
        counterpartyHonorSignature: String? = nil,
        counterpartyHonorTimestamp: String? = nil,
        counterpartyPartSignature: String? = nil,
        counterpartyPartTimestamp: String? = nil,
        creatorHonorSignature: String? = nil,
        creatorHonorTimestamp: String? = nil,
        creatorPartSignature: String? = nil,
        creatorPartTimestamp: String? = nil,
        creatorDissolveSignature: String? = nil,
        creatorDissolveTimestamp: String? = nil,
        counterpartyDissolveSignature: String? = nil,
        counterpartyDissolveTimestamp: String? = nil,
        signatureVersion: Int = 1,
        createdAt: Date,
        updatedAt: Date,
        isReadOnly: Bool = false,
        isTagged: Bool = false
    ) {
        self.id = id
        self.spaceID = spaceID
        self.message = message
        self.payloadHash = payloadHash ?? message.sha256HashedString
        self.creatorPublicKey = creatorPublicKey
        self.creatorSignature = creatorSignature
        self.counterpartyPublicKey = counterpartyPublicKey
        self.counterpartySignSignature = counterpartySignSignature
        self.counterpartySignTimestamp = counterpartySignTimestamp
        self.counterpartyHonorSignature = counterpartyHonorSignature
        self.counterpartyHonorTimestamp = counterpartyHonorTimestamp
        self.counterpartyPartSignature = counterpartyPartSignature
        self.counterpartyPartTimestamp = counterpartyPartTimestamp
        self.creatorHonorSignature = creatorHonorSignature
        self.creatorHonorTimestamp = creatorHonorTimestamp
        self.creatorPartSignature = creatorPartSignature
        self.creatorPartTimestamp = creatorPartTimestamp
        self.creatorDissolveSignature = creatorDissolveSignature
        self.creatorDissolveTimestamp = creatorDissolveTimestamp
        self.counterpartyDissolveSignature = counterpartyDissolveSignature
        self.counterpartyDissolveTimestamp = counterpartyDissolveTimestamp
        self.signatureVersion = signatureVersion
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isReadOnly = isReadOnly
        self.isTagged = isTagged
    }
}
