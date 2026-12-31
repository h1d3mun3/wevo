//
//  SpaceMigrationPlan.swift
//  Wevo
//
//  Created on 4/6/26.
//

import Foundation
import SwiftData
import Synchronization

enum SpaceMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self] }
    static var stages: [MigrationStage] { [migrateV1toV2, migrateV2toV3, migrateV3toV4] }

    /// V1 → V2: lightweight — nodeURLs is added with default [].
    private static let migrateV1toV2 = MigrationStage.lightweight(
        fromVersion: SchemaV1.self,
        toVersion: SchemaV2.self
    )

    /// Temporary in-memory store to pass urlString values from willMigrate to didMigrate.
    /// Cleared immediately after didMigrate completes. Mutex-guarded rather than plain static
    /// storage because the migration closures are nonisolated and SwiftData makes no promise about
    /// which thread runs them.
    private static let migrationMapping = Mutex<[String: String]>([:])

    /// V2 → V3: custom — copies urlString → nodeURLs[0] for records where nodeURLs is still empty,
    /// then urlString is dropped as part of the schema change.
    private static let migrateV2toV3 = MigrationStage.custom(
        fromVersion: SchemaV2.self,
        toVersion: SchemaV3.self,
        willMigrate: { context in
            let spaces = try context.fetch(FetchDescriptor<SchemaV2.SpaceSwiftData>())
            migrationMapping.withLock { mapping in
                for space in spaces where !space.urlString.isEmpty && space.nodeURLs.isEmpty {
                    mapping[space.id.uuidString] = space.urlString
                }
            }
        },
        didMigrate: { context in
            let spaces = try context.fetch(FetchDescriptor<SchemaV3.SpaceSwiftData>())
            let mapping = migrationMapping.withLock { $0 }
            for space in spaces {
                if let urlString = mapping[space.id.uuidString] {
                    space.nodeURLs = [urlString]
                }
            }
            try context.save()
            migrationMapping.withLock { $0 = [:] }
        }
    )

    /// V3 → V4: lightweight — only adds the tables of the two tagged models.
    private static let migrateV3toV4 = MigrationStage.lightweight(
        fromVersion: SchemaV3.self,
        toVersion: SchemaV4.self
    )
}
