//
//  SchemaV2.swift
//  Wevo
//

import Foundation
import SwiftData

/// Intermediate schema: both urlString and nodeURLs present.
/// Matches stores on devices that ran the multi-node feature branch before this migration was introduced.
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [SchemaV2.SpaceSwiftData.self, ProposeSwiftData.self, ContactSwiftData.self]
    }

    @Model
    final class SpaceSwiftData {
        var id: UUID = UUID()
        var name: String = ""
        var urlString: String = ""
        var nodeURLs: [String] = []
        var defaultIdentityID: UUID?
        var orderIndex: Int = 0
        var createdAt: Date = Date()
        var updatedAt: Date = Date()

        init(
            id: UUID,
            name: String,
            urlString: String,
            nodeURLs: [String],
            defaultIdentityID: UUID?,
            orderIndex: Int,
            createdAt: Date,
            updatedAt: Date
        ) {
            self.id = id
            self.name = name
            self.urlString = urlString
            self.nodeURLs = nodeURLs
            self.defaultIdentityID = defaultIdentityID
            self.orderIndex = orderIndex
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }
}
