//
//  LoadIdentitiesWithDefaultSelectionUseCase.swift
//  Wevo
//
//  Created on 3/17/26.
//

import Foundation

protocol LoadIdentitiesWithDefaultSelectionUseCase {
    /// Returns the identities that can be used and the one that should be selected by default (the first, or nil if empty)
    func execute() throws -> ([Identity], RecordRowID?)
}

struct LoadIdentitiesWithDefaultSelectionUseCaseImpl {
    let keychainRepository: KeychainRepository

    init(keychainRepository: KeychainRepository) {
        self.keychainRepository = keychainRepository
    }
}

extension LoadIdentitiesWithDefaultSelectionUseCaseImpl: LoadIdentitiesWithDefaultSelectionUseCase {
    func execute() throws -> ([Identity], RecordRowID?) {
        let loadedIdentities = try keychainRepository.getAllIdentities().filter { !$0.isReadOnly }
        return (loadedIdentities, loadedIdentities.first?.rowID)
    }
}
