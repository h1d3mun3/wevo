//
//  SchemaV3.swift
//  Wevo
//

import Foundation
import SwiftData

/// Target schema: nodeURLs only, urlString removed.
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] {
        [SpaceSwiftData.self, ProposeSwiftData.self, ContactSwiftData.self]
    }
}
