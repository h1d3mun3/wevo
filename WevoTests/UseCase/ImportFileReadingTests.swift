//
//  ImportFileReadingTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// The version of a file stands for the suite of its content (Decision 0008).
struct ImportFileReadingTests {
    private struct File: Codable, Equatable {
        let version: Int
        let text: String
    }

    private func read(version: Int) throws -> File {
        let data = try JSONEncoder().encode(File(version: version, text: "text"))
        return try decodeImportData(File.self, from: data, decoder: JSONDecoder())
    }

    /// Permanent once released.
    @Test func testVersionOfEachSuite() {
        #expect(SignatureSuiteID.p256V1.fileVersion == 1)
        #expect(SignatureSuiteID.mldsa65V1.fileVersion == 2)
        #expect(Set(SignatureSuiteID.allCases.map(\.fileVersion)).count == SignatureSuiteID.allCases.count)
    }

    @Test(arguments: [1, 2])
    func testReadsTheVersionOfEverySuite(version: Int) throws {
        #expect(try read(version: version) == File(version: version, text: "text"))
    }

    @Test func testAsksToUpdateForTheVersionOfALaterSuite() {
        #expect(throws: ImportFileError.newerVersion) { try read(version: 3) }
    }

    @Test(arguments: [0, -1])
    func testOtherVersionsAreUnreadable(version: Int) {
        #expect(throws: ImportFileError.unreadable) { try read(version: version) }
    }
}
