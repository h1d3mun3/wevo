//
//  GetFingerprintUseCase.swift
//  Wevo
//

import Foundation

protocol GetFingerprintUseCase {
    func execute(jwkPublicKey: String) -> String
}

struct GetFingerprintUseCaseImpl: GetFingerprintUseCase {
    func execute(jwkPublicKey: String) -> String {
        PublicKeyMaterial.fingerprintDisplay(for: jwkPublicKey)
    }
}
