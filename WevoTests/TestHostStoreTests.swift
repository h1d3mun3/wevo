//
//  TestHostStoreTests.swift
//  WevoTests
//

import Foundation
import SwiftData
import Testing
@testable import Wevo

/// The app runs as the host of these tests. On a Mac its store would be the user's own.
struct TestHostStoreTests {
    /// Written out here like the key in `CloudKitMirroringFlagTests`, and for the same reasons.
    @Test func testPlanAsksForAnInMemoryStore() {
        #expect(ProcessInfo.processInfo.environment["WEVO_IN_MEMORY_STORE"] != nil)
    }

    @Test func testHostDoesNotOpenTheRealStore() {
        #expect(WevoApp.storeConfiguration.isStoredInMemoryOnly)
        #expect(WevoApp().sharedModelContainer.configurations.map(\.isStoredInMemoryOnly) == [true])
    }
}
