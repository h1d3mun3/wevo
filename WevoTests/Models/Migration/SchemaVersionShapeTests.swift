//
//  SchemaVersionShapeTests.swift
//  WevoTests
//

import Testing
import CoreData
import Foundation
import SwiftData
@testable import Wevo

/// Pins the model shape of every schema version.
///
/// A store records a hash of each entity it was written with, and `SpaceMigrationPlan` only
/// recognizes a store whose hashes match one of its versions. If a past version's hashes change,
/// stores written by a released build stop opening and the app cannot launch.
///
/// The expected hashes were read from stores written by the code of releases 1.0.0 and 3.0.0 (V3),
/// and by the code just before this suite was added (V1 and V2, which no release writes). V4 only
/// adds entities, so the V3 hashes are repeated there. Those of the new entities were read from the
/// first store written with them.
/// **Do not update an expectation to make a test pass**: change the current models in a new
/// schema version instead, and add an expectation for it here.
///
/// The hashes leave out some of a model, such as default values, so each version's properties are
/// pinned as text too. One change goes unnoticed: a `UUID()` default replaced by a fixed UUID,
/// because SwiftData evaluates a default once per process and only the result can be read.
struct SchemaVersionShapeTests {

    private struct Expectation {
        let schema: any VersionedSchema.Type
        let version: String
        let shape: String
        let hashes: [String: String]
    }

    /// One entry per version in the migration plan, oldest first.
    private static let expectations = [
        Expectation(
            schema: SchemaV1.self,
            version: "1.0.0",
            shape: [contactShape, proposeShape, """
                SpaceSwiftData
                  createdAt: Date = now
                  defaultIdentityID: Optional<UUID> = nil
                  id: UUID = some UUID
                  name: String = ""
                  orderIndex: Int = 0
                  updatedAt: Date = now
                  urlString: String = ""
                """].joined(separator: "\n"),
            hashes: [
                "SpaceSwiftData": "ip/kulBLCpuO1hnvGUr9oZ2M7s69ZlaUR1eKczDBRZw=",
                "ProposeSwiftData": proposeHash,
                "ContactSwiftData": contactHash
            ]
        ),
        Expectation(
            schema: SchemaV2.self,
            version: "2.0.0",
            shape: [contactShape, proposeShape, """
                SpaceSwiftData
                  createdAt: Date = now
                  defaultIdentityID: Optional<UUID> = nil
                  id: UUID = some UUID
                  name: String = ""
                  nodeURLs: Array<String> = [] options [transformable with Optional("NSSecureUnarchiveFromData")]
                  orderIndex: Int = 0
                  updatedAt: Date = now
                  urlString: String = ""
                """].joined(separator: "\n"),
            hashes: [
                "SpaceSwiftData": "x7iiPP/3ZsI87LSoGz/I5XgylSIOk6BmzmFhQ3yunzY=",
                "ProposeSwiftData": proposeHash,
                "ContactSwiftData": contactHash
            ]
        ),
        Expectation(
            schema: SchemaV3.self,
            version: "3.0.0",
            shape: [contactShape, proposeShape, """
                SpaceSwiftData
                  createdAt: Date = now
                  defaultIdentityID: Optional<UUID> = nil
                  id: UUID = some UUID
                  name: String = ""
                  nodeURLs: Array<String> = [] options [transformable with Optional("NSSecureUnarchiveFromData")]
                  orderIndex: Int = 0
                  updatedAt: Date = now
                """].joined(separator: "\n"),
            hashes: [
                "SpaceSwiftData": "R+x3+tykfcfitQZOjqNAIBUYMH5Afb5K0bl/faOmQuc=",
                "ProposeSwiftData": proposeHash,
                "ContactSwiftData": contactHash
            ]
        ),
        Expectation(
            schema: SchemaV4.self,
            version: "4.0.0",
            shape: [contactShape, proposeShape, """
                SpaceSwiftData
                  createdAt: Date = now
                  defaultIdentityID: Optional<UUID> = nil
                  id: UUID = some UUID
                  name: String = ""
                  nodeURLs: Array<String> = [] options [transformable with Optional("NSSecureUnarchiveFromData")]
                  orderIndex: Int = 0
                  updatedAt: Date = now
                TaggedContact
                  createdAt: Date = now
                  id: UUID = some UUID
                  nickname: String = ""
                  publicKey: String = ""
                  suiteID: String = ""
                TaggedPropose
                  counterpartyDissolveSignature: Optional<String> = nil
                  counterpartyDissolveTimestamp: Optional<String> = nil
                  counterpartyHonorSignature: Optional<String> = nil
                  counterpartyHonorTimestamp: Optional<String> = nil
                  counterpartyPartSignature: Optional<String> = nil
                  counterpartyPartTimestamp: Optional<String> = nil
                  counterpartyPublicKey: String = ""
                  counterpartySignSignature: Optional<String> = nil
                  counterpartySignTimestamp: Optional<String> = nil
                  createdAt: Date = now
                  creatorDissolveSignature: Optional<String> = nil
                  creatorDissolveTimestamp: Optional<String> = nil
                  creatorHonorSignature: Optional<String> = nil
                  creatorHonorTimestamp: Optional<String> = nil
                  creatorPartSignature: Optional<String> = nil
                  creatorPartTimestamp: Optional<String> = nil
                  creatorPublicKey: String = ""
                  creatorSignature: String = ""
                  id: UUID = some UUID
                  message: String = ""
                  payloadHash: String = ""
                  signatureVersion: Int = 0
                  spaceID: UUID = some UUID
                  suiteID: String = ""
                  updatedAt: Date = now
                """].joined(separator: "\n"),
            hashes: [
                "SpaceSwiftData": "R+x3+tykfcfitQZOjqNAIBUYMH5Afb5K0bl/faOmQuc=",
                "ProposeSwiftData": proposeHash,
                "ContactSwiftData": contactHash,
                "TaggedPropose": "2CoxzWhnpcJroNg/TBlNKFTD7kkhd10zgh5fJiXdc/8=",
                "TaggedContact": "bik1wpAHA2DQsu7ZAEg8fqRDlhZ+o4chs0hgC1bSBT4="
            ]
        )
    ]

    // Propose and Contact have the same shape in every version.
    private static let proposeHash = "SohOuXVK0uGH4dWfozcpPhfBN0pNJrEOg/YcLeSAXf0="
    private static let contactHash = "nyB6ZRQDwPKP31m3hnhd9mWB5ZSpad3j3y/ccWJ7s4s="

    private static let contactShape = """
        ContactSwiftData
          createdAt: Date = now
          id: UUID = some UUID
          nickname: String = ""
          publicKey: String = ""
        """

    private static let proposeShape = """
        ProposeSwiftData
          counterpartyDissolveSignature: Optional<String> = nil
          counterpartyDissolveTimestamp: Optional<String> = nil
          counterpartyHonorSignature: Optional<String> = nil
          counterpartyHonorTimestamp: Optional<String> = nil
          counterpartyPartSignature: Optional<String> = nil
          counterpartyPartTimestamp: Optional<String> = nil
          counterpartyPublicKey: String = ""
          counterpartySignSignature: Optional<String> = nil
          counterpartySignTimestamp: Optional<String> = nil
          createdAt: Date = now
          creatorDissolveSignature: Optional<String> = nil
          creatorDissolveTimestamp: Optional<String> = nil
          creatorHonorSignature: Optional<String> = nil
          creatorHonorTimestamp: Optional<String> = nil
          creatorPartSignature: Optional<String> = nil
          creatorPartTimestamp: Optional<String> = nil
          creatorPublicKey: String = ""
          creatorSignature: String = ""
          id: UUID = some UUID
          message: String = ""
          payloadHash: String = ""
          signatureVersion: Int = 1
          spaceID: UUID = some UUID
          updatedAt: Date = now
        """

    // MARK: - Tests

    /// Without this, a version added to the plan would have nothing pinned.
    @Test func testEveryVersionInThePlanIsPinned() {
        #expect(
            SpaceMigrationPlan.schemas.map { ObjectIdentifier($0) }
                == Self.expectations.map { ObjectIdentifier($0.schema) },
            "Every version in SpaceMigrationPlan.schemas needs an expectation in this suite, in the same order."
        )
    }

    @Test func testVersionIdentifiers() {
        for expected in Self.expectations {
            #expect("\(expected.schema.versionIdentifier)" == expected.version)
        }
    }

    @Test func testShapes() {
        for expected in Self.expectations {
            #expect(shape(of: Schema(versionedSchema: expected.schema)) == expected.shape, "\(expected.schema)")
        }
    }

    @Test func testStoredEntityHashes() throws {
        for expected in Self.expectations {
            let hashes = try storedEntityHashes(of: Schema(versionedSchema: expected.schema))
            #expect(hashes == expected.hashes, "\(expected.schema)")
        }
    }

    /// The app must open its store with the newest version in the plan, or existing stores fail to
    /// open. It records version 1.0.0 whatever the models are, as every release has.
    @Test func testAppSchemaIsTheNewestVersion() throws {
        let newest = try #require(SpaceMigrationPlan.schemas.last)
        #expect(ObjectIdentifier(CurrentSchema.self) == ObjectIdentifier(newest))

        let expected = try #require(Self.expectations.last)
        #expect(shape(of: WevoApp.schema) == expected.shape)
        #expect(try storedEntityHashes(of: WevoApp.schema) == expected.hashes)
        #expect("\(WevoApp.schema.version)" == "1.0.0")
    }

    // MARK: - Helpers

    /// Describes every entity and property, sorted by name. Anything beyond a name, type and
    /// default is written only when it is set. SwiftData itself sets the option on `[String]`.
    private func shape(of schema: Schema) -> String {
        var lines: [String] = []
        for entity in schema.entities.sorted(by: { $0.name < $1.name }) {
            lines.append(entity.name)
            if let parent = entity.superentityName { lines.append("  inherits \(parent)") }
            for index in entity.indices { lines.append("  index \(index)") }
            for constraint in entity.uniquenessConstraints { lines.append("  unique \(constraint)") }
            for relationship in entity.relationships.sorted(by: { $0.name < $1.name }) {
                lines.append("  relationship \(relationship)")
            }
            for attribute in entity.attributes.sorted(by: { $0.name < $1.name }) {
                var line = "  \(attribute.name): \(attribute.valueType) = \(describe(attribute.defaultValue))"
                if !attribute.options.isEmpty { line += " options \(attribute.options)" }
                if !attribute.originalName.isEmpty { line += " was \(attribute.originalName)" }
                if let modifier = attribute.hashModifier { line += " hashModifier \(modifier)" }
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n")
    }

    private func describe(_ defaultValue: Any?) -> String {
        switch defaultValue {
        case nil: "nil"
        // Evaluated at some point in this process, so a day is ample.
        case let date as Date where abs(date.timeIntervalSinceNow) < 86_400: "now"
        case is UUID: "some UUID"
        case let value?: String(reflecting: value)
        }
    }

    /// Creates an empty store with `schema` and returns the entity hashes recorded in the file.
    private func storedEntityHashes(of schema: Schema) throws -> [String: String] {
        let directory = URL.temporaryDirectory.appending(
            path: "SchemaVersionShapeTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Wevo.store", directoryHint: .notDirectory)

        _ = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
        )
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(ofType: NSSQLiteStoreType, at: url)
        let hashes = try #require(metadata[NSStoreModelVersionHashesKey] as? [String: Data])
        return hashes.mapValues { $0.base64EncodedString() }
    }
}
