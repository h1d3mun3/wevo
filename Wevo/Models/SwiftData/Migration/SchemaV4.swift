//
//  SchemaV4.swift
//  Wevo
//

import Foundation
import SwiftData

/// Adds the models for proposes and contacts of suites other than P-256 (Decision 0009). The V3
/// models are the same classes, so nothing in existing records changes.
///
/// The names and properties of the new models are permanent once they are in the CloudKit production
/// schema. That schema only allows additions, and needs a default or an optional everywhere.
enum SchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)
    static var models: [any PersistentModel.Type] {
        SchemaV3.models + [TaggedPropose.self, TaggedContact.self]
    }

    typealias SpaceSwiftData = SchemaV3.SpaceSwiftData
    typealias ProposeSwiftData = SchemaV3.ProposeSwiftData
    typealias ContactSwiftData = SchemaV3.ContactSwiftData

    /// A propose whose participants use a suite other than P-256.
    @Model
    final class TaggedPropose {
        var id: UUID = UUID()
        /// `SignatureSuiteID` of the participants' keys. Empty or unknown means read-only.
        var suiteID: String = ""
        var message: String = ""       // Original message
        var payloadHash: String = ""   // SHA256 hash (sent as contentHash to API)
        var spaceID: UUID = UUID()
        var createdAt: Date = Date()
        var updatedAt: Date = Date()

        /// Creator's public key (JWK format)
        var creatorPublicKey: String = ""

        /// Signature attached by the Creator at creation time (Base64)
        var creatorSignature: String = ""

        /// Counterparty's public key (JWK format)
        var counterpartyPublicKey: String = ""

        /// Counterparty's signature (nil = unsigned)
        var counterpartySignSignature: String? = nil

        /// Timestamp used in the Counterparty's sign message (ISO8601, nil = unsigned)
        var counterpartySignTimestamp: String? = nil

        /// Counterparty's honor signature (nil = not yet executed)
        var counterpartyHonorSignature: String? = nil

        /// Timestamp used in the Counterparty's honor message (ISO8601, nil = not yet executed)
        var counterpartyHonorTimestamp: String? = nil

        /// Counterparty's part signature (nil = not yet executed)
        var counterpartyPartSignature: String? = nil

        /// Timestamp used in the Counterparty's part message (ISO8601, nil = not yet executed)
        var counterpartyPartTimestamp: String? = nil

        /// Creator's honor signature (nil = not yet executed)
        var creatorHonorSignature: String? = nil

        /// Timestamp used in the Creator's honor message (ISO8601, nil = not yet executed)
        var creatorHonorTimestamp: String? = nil

        /// Creator's part signature (nil = not yet executed)
        var creatorPartSignature: String? = nil

        /// Timestamp used in the Creator's part message (ISO8601, nil = not yet executed)
        var creatorPartTimestamp: String? = nil

        /// Creator's dissolve signature (nil = not dissolved by creator)
        var creatorDissolveSignature: String? = nil

        /// Timestamp used in the Creator's dissolve message (ISO8601, nil = not dissolved by creator)
        var creatorDissolveTimestamp: String? = nil

        /// Counterparty's dissolve signature (nil = not dissolved by counterparty)
        var counterpartyDissolveSignature: String? = nil

        /// Timestamp used in the Counterparty's dissolve message (ISO8601, nil = not dissolved by counterparty)
        var counterpartyDissolveTimestamp: String? = nil

        /// The layout of the signed messages. 0, the value if it is missing, is no version at all.
        var signatureVersion: Int = 0

        init(
            id: UUID,
            suiteID: String,
            message: String,
            payloadHash: String,
            spaceID: UUID,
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
            signatureVersion: Int,
            createdAt: Date,
            updatedAt: Date
        ) {
            self.id = id
            self.suiteID = suiteID
            self.message = message
            self.payloadHash = payloadHash
            self.spaceID = spaceID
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
        }
    }

    /// A contact whose key belongs to a suite other than P-256.
    @Model
    final class TaggedContact {
        var id: UUID = UUID()
        /// `SignatureSuiteID` of the key. Empty or unknown means read-only.
        var suiteID: String = ""
        var nickname: String = ""
        var publicKey: String = ""
        var createdAt: Date = Date()

        init(
            id: UUID,
            suiteID: String,
            nickname: String,
            publicKey: String,
            createdAt: Date
        ) {
            self.id = id
            self.suiteID = suiteID
            self.nickname = nickname
            self.publicKey = publicKey
            self.createdAt = createdAt
        }
    }
}
