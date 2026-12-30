//
//  SchemaV3.swift
//  Wevo
//

import Foundation
import SwiftData

/// Target schema: nodeURLs only, urlString removed.
/// Every App Store release from 1.0.0 to 3.0.0 writes this version, so these models must not change:
/// add a new schema version instead.
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] {
        [SchemaV3.SpaceSwiftData.self, SchemaV3.ProposeSwiftData.self, SchemaV3.ContactSwiftData.self]
    }

    @Model
    final class SpaceSwiftData {
        var id: UUID = UUID()
        var name: String = ""
        /// All node URLs (primary + peers).
        var nodeURLs: [String] = []
        var defaultIdentityID: UUID?
        var orderIndex: Int = 0
        var createdAt: Date = Date()
        var updatedAt: Date = Date()

        init(
            id: UUID,
            name: String,
            nodeURLs: [String],
            defaultIdentityID: UUID?,
            orderIndex: Int,
            createdAt: Date,
            updatedAt: Date
        ) {
            self.id = id
            self.name = name
            self.nodeURLs = nodeURLs
            self.defaultIdentityID = defaultIdentityID
            self.orderIndex = orderIndex
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    /// Propose model persisted using SwiftData
    /// Must have optional or default values for CloudKit compatibility
    @Model
    final class ProposeSwiftData {
        var id: UUID = UUID()
        var message: String = ""       // Original message
        var payloadHash: String = ""   // SHA256 hash (sent as contentHash to API)
        var spaceID: UUID = UUID()
        var createdAt: Date = Date()
        var updatedAt: Date = Date()

        // MARK: - Participant Fields (1:1 PoC)

        /// Creator's public key (JWK format)
        var creatorPublicKey: String = ""

        /// Signature attached by the Creator at creation time (Base64 DER)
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

        /// Signature scheme version applied to all signatures on this Propose
        var signatureVersion: Int = 1

        init(
            id: UUID,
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
            signatureVersion: Int = 1,
            createdAt: Date,
            updatedAt: Date
        ) {
            self.id = id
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

    @Model
    final class ContactSwiftData {
        var id: UUID = UUID()
        var nickname: String = ""
        var publicKey: String = ""
        var createdAt: Date = Date()

        init(
            id: UUID,
            nickname: String,
            publicKey: String,
            createdAt: Date
        ) {
            self.id = id
            self.nickname = nickname
            self.publicKey = publicKey
            self.createdAt = createdAt
        }
    }
}
