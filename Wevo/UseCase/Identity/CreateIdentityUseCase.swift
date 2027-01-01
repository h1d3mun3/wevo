//
//  CreateIdentityUseCase.swift
//  Wevo
//
//  Created by hidemune on 3/9/26.
//

import Foundation
import os

protocol CreateIdentityUseCase {
    func execute(nickname: String) throws
}

struct CreateIdentityUseCaseImpl {
    let keychainRepository: KeychainRepository
    
    init(keychainRepository: KeychainRepository) {
        self.keychainRepository = keychainRepository
    }
}

extension CreateIdentityUseCaseImpl: CreateIdentityUseCase {
    func execute(nickname: String) throws {
        // Generate a key pair. Note: this is a software key stored as raw bytes in the
        // Keychain (exportable for the .wevo-identity portability feature) — it is NOT a Secure
        // Enclave key, which cannot be exported.
        let privateKey = try PrivateKeyMaterial.make(.p256V1)
        
        // Save to Keychain
        let id = UUID()
        let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        try keychainRepository.createIdentity(
            id: id,
            nickname: trimmedNickname,
            privateKey: privateKey
        )
        
        // Log the public key (for debugging)
        let publicKey = (try? privateKey.publicKey) ?? ""
        
        Logger.identity.info("Identity Key saved successfully")
        Logger.identity.debug("ID: \(id, privacy: .private), Nickname: \(trimmedNickname, privacy: .private), PublicKey: \(publicKey, privacy: .private)")
    }
}
