//
//  EditSpaceViewModel.swift
//  Wevo
//

import SwiftUI
import os

@Observable
@MainActor
final class EditSpaceViewModel {
    var name: String
    var url: String
    var isSaving: Bool = false
    var errorMessage: String?
    var identities: [Identity] = []
    var selectedIdentity: Identity?
    var showIdentityPicker = false
    var shouldDismiss = false

    var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !isSaving &&
        (name != space.name || url != (space.url ?? "") || defaultIdentityID != space.defaultIdentityID)
    }

    /// A default that cannot be found, perhaps because its Keychain item has not synced yet, is kept
    /// until another one is chosen. There is no way to choose none.
    private var defaultIdentityID: UUID? {
        selectedIdentity?.id ?? space.defaultIdentityID
    }

    /// What to show in place of the default identity while none is selected.
    var noIdentityText: String {
        if space.defaultIdentityID == nil { return "None" }
        return couldNotLoadIdentities ? "Could not be read" : "Not found on this device"
    }

    /// Then nothing is known about the default: it may well be on this device.
    private var couldNotLoadIdentities = false

    let space: Space
    let onUpdate: () -> Void
    private let deps: any DependencyContainer

    init(space: Space, onUpdate: @escaping () -> Void, deps: any DependencyContainer) {
        self.space = space
        self.onUpdate = onUpdate
        self.deps = deps
        self.name = space.name
        self.url = space.url ?? ""
    }

    func loadIdentities() {
        let useCase = GetAllIdentitiesUseCaseImpl(keychainRepository: deps.keychainRepository)
        do {
            let all = try useCase.execute()
            couldNotLoadIdentities = false
            identities = all.filter { !$0.isReadOnly }
            // From all of them: a read-only default is not offered, but it is still the default.
            selectedIdentity = all.first { $0.id == space.defaultIdentityID }
        } catch {
            couldNotLoadIdentities = true
            Logger.identity.error("Error loading identities: \(error, privacy: .public)")
        }
    }

    func saveChanges() async {
        isSaving = true
        errorMessage = nil
        let useCase = EditSpaceUseCaseImpl(
            spaceRepository: deps.spaceRepository,
            getSpaceUseCase: GetSpaceUseCaseImpl(spaceRepository: deps.spaceRepository)
        )
        do {
            try await useCase.execute(
                id: space.id,
                name: name,
                primaryURL: url,
                defaultIdentityID: defaultIdentityID
            )
            isSaving = false
            onUpdate()
            shouldDismiss = true
        } catch {
            Logger.space.error("Failed to update space: \(error, privacy: .public)")
            errorMessage = "Failed to save: \(error.localizedDescription)"
            isSaving = false
        }
    }
}
