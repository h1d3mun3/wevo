//
//  LoadIdentitiesWithDefaultSelectionUseCase.swift
//  Wevo
//
//  Created on 3/17/26.
//

import Foundation

protocol LoadIdentitiesWithDefaultSelectionUseCase {
    /// Returns the identities that can be used and the ID that should be selected by default (first identity's ID, or nil if empty)
    func execute() throws -> ([Identity], UUID?)
}

struct LoadIdentitiesWithDefaultSelectionUseCaseImpl {
    let keychainRepository: KeychainRepository

    init(keychainRepository: KeychainRepository) {
        self.keychainRepository = keychainRepository
    }
}

extension LoadIdentitiesWithDefaultSelectionUseCaseImpl: LoadIdentitiesWithDefaultSelectionUseCase {
    func execute() throws -> ([Identity], UUID?) {
        let loadedIdentities = try keychainRepository.getAllIdentities().filter { !$0.isReadOnly }
        let defaultSelectedID = loadedIdentities.first?.id
        return (loadedIdentities, defaultSelectedID)
    }
}
