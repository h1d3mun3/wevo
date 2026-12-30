//
//  SchemaV1.swift
//  Wevo
//

import Foundation
import SwiftData

/// Original schema: urlString only, no nodeURLs.
/// Matches stores created from the main branch.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [SchemaV1.SpaceSwiftData.self, ProposeSwiftData.self, ContactSwiftData.self]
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
}
