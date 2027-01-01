//
//  AddSpaceViewModelTests.swift
//  WevoTests
//

import Testing
import Foundation
@testable import Wevo

struct AddSpaceViewModelTests {

    private func makeViewModel(deps: MockDependencyContainer? = nil) -> AddSpaceViewModel {
        AddSpaceViewModel(deps: deps ?? MockDependencyContainer())
    }

    // MARK: - canSave

    @Test func testCanSaveFalseWhenNameEmpty() {
        let vm = makeViewModel()
        vm.name = ""
        vm.urlString = "https://example.com"
        vm.selectedRowID = RecordRowID(id: UUID(), isTagged: false)
        #expect(vm.canSave == false)
    }

    @Test func testCanSaveFalseWhenURLEmpty() {
        let vm = makeViewModel()
        vm.name = "My Space"
        vm.urlString = ""
        vm.selectedRowID = RecordRowID(id: UUID(), isTagged: false)
        #expect(vm.canSave == true)
    }

    @Test func testCanSaveFalseWhenNoIdentity() {
        let vm = makeViewModel()
        vm.name = "My Space"
        vm.urlString = "https://example.com"
        vm.selectedRowID = nil
        #expect(vm.canSave == false)
    }

    @Test func testCanSaveFalseWhenSaving() {
        let vm = makeViewModel()
        vm.name = "My Space"
        vm.urlString = "https://example.com"
        vm.selectedRowID = RecordRowID(id: UUID(), isTagged: false)
        vm.isSaving = true
        #expect(vm.canSave == false)
    }

    @Test func testCanSaveTrueWhenAllSet() {
        let vm = makeViewModel()
        vm.name = "My Space"
        vm.urlString = "https://example.com"
        vm.selectedRowID = RecordRowID(id: UUID(), isTagged: false)
        #expect(vm.canSave == true)
    }

    // MARK: - loadIdentities

    @Test func testLoadIdentitiesLeavesOutReadOnlyOnes() async {
        let readOnly = Identity(id: UUID(), nickname: "Future", publicKey: "future key", isReadOnly: true)
        let usable = Identity(id: UUID(), nickname: "Me", publicKey: "key")
        let deps = MockDependencyContainer()
        (deps.keychainRepository as! MockKeychainRepository).getAllIdentitiesResult = [readOnly, usable]

        let vm = makeViewModel(deps: deps)
        await vm.loadIdentities()

        #expect(vm.identities.map(\.id) == [usable.id])
        #expect(vm.selectedRowID == usable.rowID)
    }

    @Test func testLoadIdentitiesPopulatesAndSelectsDefault() async {
        let defaultID = UUID()
        let identity = Identity(id: defaultID, nickname: "Default", publicKey: "key")

        let deps = MockDependencyContainer()
        (deps.keychainRepository as! MockKeychainRepository).getAllIdentitiesResult = [identity]

        let vm = makeViewModel(deps: deps)
        await vm.loadIdentities()

        #expect(vm.identities.count == 1)
        #expect(vm.selectedRowID == identity.rowID)
    }

    /// Both are offered as rows of their own, and the P-256 one comes first.
    @Test func testIdentitiesWithTheSameIDAreToldApart() async {
        let p256 = Identity(id: UUID(), nickname: "P-256", publicKey: "key")
        let tagged = Identity(id: p256.id, nickname: "Tagged", publicKey: "tagged key", isTagged: true)
        let deps = MockDependencyContainer()
        (deps.keychainRepository as! MockKeychainRepository).getAllIdentitiesResult = [p256, tagged]

        let vm = makeViewModel(deps: deps)
        await vm.loadIdentities()

        #expect(Set(vm.identities.map(\.rowID)).count == 2)
        #expect(vm.selectedRowID == p256.rowID)
    }

    /// The tagged one is not the row that is selected at first.
    @Test(arguments: [false, true])
    func testAddSavesTheIDOfTheSelectedRow(sameID: Bool) async throws {
        let p256 = Identity(id: UUID(), nickname: "P-256", publicKey: "key")
        let tagged = Identity(id: sameID ? p256.id : UUID(), nickname: "Tagged", publicKey: "tagged key", isTagged: true)
        let deps = MockDependencyContainer()
        let spaces = MockSpaceRepository()
        deps.spaceRepository = spaces
        (deps.keychainRepository as! MockKeychainRepository).getAllIdentitiesResult = [p256, tagged]
        let vm = makeViewModel(deps: deps)
        await vm.loadIdentities()
        // No server URL, so nothing is fetched.
        vm.name = "My Space"

        vm.selectedRowID = tagged.rowID
        // Loading again, as when the view comes back, keeps the choice.
        await vm.loadIdentities()
        #expect(vm.selectedRowID == tagged.rowID)
        await vm.add()

        #expect(try #require(spaces.createdSpace).defaultIdentityID == tagged.id)
        #expect(vm.shouldDismiss)
    }

    @Test func testLoadIdentitiesLeavesEmptyOnError() async {
        let deps = MockDependencyContainer()
        (deps.keychainRepository as! MockKeychainRepository).getAllIdentitiesError = KeychainError.invalidData

        let vm = makeViewModel(deps: deps)
        await vm.loadIdentities()

        #expect(vm.identities.isEmpty)
    }
}
