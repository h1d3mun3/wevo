//
//  SchemaV1.swift
//  Wevo
//

import Foundation
import SwiftData

/// Original schema: urlString only, no nodeURLs.
/// Matches stores created from the main branch.
/// No App Store release writes this version (1.0.0 already wrote V3).
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [SchemaV1.SpaceSwiftData.self, SchemaV1.ProposeSwiftData.self, SchemaV1.ContactSwiftData.self]
    }

    @Model
    final class SpaceSwiftData {
        var id: UUID = UUID()
        var name: String = ""
        var urlString: String = ""
        var defaultIdentityID: UUID?
        var orderIndex: Int = 0
        var createdAt: Date = Date()
        var updatedAt: Date = Date()

        init(
            id: UUID,
            name: String,
            urlString: String,
            defaultIdentityID: UUID?,
            orderIndex: Int,
            createdAt: Date,
            updatedAt: Date
        ) {
            self.id = id
            self.name = name
            self.urlString = urlString
            self.defaultIdentityID = defaultIdentityID
            self.orderIndex = orderIndex
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    final class ProposeSwiftData {
        var id: UUID = UUID()
        var message: String = ""
        var payloadHash: String = ""
        var spaceID: UUID = UUID()
        var createdAt: Date = Date()
        var updatedAt: Date = Date()
        var creatorPublicKey: String = ""
        var creatorSignature: String = ""
        var counterpartyPublicKey: String = ""
        var counterpartySignSignature: String? = nil
        var counterpartySignTimestamp: String? = nil
        var counterpartyHonorSignature: String? = nil
        var counterpartyHonorTimestamp: String? = nil
        var counterpartyPartSignature: String? = nil
        var counterpartyPartTimestamp: String? = nil
        var creatorHonorSignature: String? = nil
        var creatorHonorTimestamp: String? = nil
        var creatorPartSignature: String? = nil
        var creatorPartTimestamp: String? = nil
        var creatorDissolveSignature: String? = nil
        var creatorDissolveTimestamp: String? = nil
        var counterpartyDissolveSignature: String? = nil
        var counterpartyDissolveTimestamp: String? = nil
        var signatureVersion: Int = 1

        init() {}
    }

    @Model
    final class ContactSwiftData {
        var id: UUID = UUID()
        var nickname: String = ""
        var publicKey: String = ""
        var createdAt: Date = Date()

        init() {}
    }
}
