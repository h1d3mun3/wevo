//
//  EditIdentityUseCase.swift
//  Wevo
//
//  Created by hidemune on 3/9/26.
//

import Foundation
import CryptoKit

protocol EditIdentityUseCase {
    func execute(_ identity: Identity, newNickname: String) throws
}

struct EditIdentityUseCaseImpl {
    private let keychainRepository: KeychainRepository
    
    init(keychainRepository: KeychainRepository) {
        self.keychainRepository = keychainRepository
    }
}

extension EditIdentityUseCaseImpl: EditIdentityUseCase {
    func execute(_ identity: Identity, newNickname: String) throws {
        let trimmedNickname = newNickname.trimmingCharacters(in: .whitespacesAndNewlines)
        try keychainRepository.updateNickname(id: identity.id, isTagged: identity.isTagged, newNickname: trimmedNickname)
    }
}
