//
//  AddSpaceViewModel.swift
//  Wevo
//

import SwiftUI
import os

@Observable
@MainActor
final class AddSpaceViewModel {
    var name: String = ""
    var urlString: String = ""
    var identities: [Identity] = []
    /// The row that is selected. Only the ID is saved: a space does not say which store it means.
    var selectedRowID: RecordRowID?
    var isSaving: Bool = false
    var saveError: String?
    var shouldDismiss = false

    var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        selectedRowID != nil &&
        !isSaving
    }

    private let deps: any DependencyContainer

    init(deps: any DependencyContainer) {
        self.deps = deps
    }

    func loadIdentities() async {
        let useCase = LoadIdentitiesWithDefaultSelectionUseCaseImpl(keychainRepository: deps.keychainRepository)
        do {
            let (loadedIdentities, defaultRowID) = try useCase.execute()
            identities = loadedIdentities
            if selectedRowID == nil {
                selectedRowID = defaultRowID
            }
        } catch {
            Logger.identity.error("Error loading identities: \(error, privacy: .public)")
            identities = []
        }
    }

    func add() async {
        guard canSave else { return }
        isSaving = true
        let useCase = AddSpaceUseCaseImpl(spaceRepository: deps.spaceRepository)
        do {
            try await useCase.execute(name: name, primaryURL: urlString, defaultIdentityID: selectedRowID?.id)
            isSaving = false
            shouldDismiss = true
        } catch {
            Logger.space.error("Error saving space: \(error, privacy: .public)")
            isSaving = false
            saveError = error.localizedDescription
        }
    }
}
