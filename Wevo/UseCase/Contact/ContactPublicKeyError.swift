//
//  ContactPublicKeyError.swift
//  Wevo
//

import Foundation

/// Why the text entered as a contact's public key was refused.
enum ContactPublicKeyError: Error, LocalizedError {
    case unusable

    var errorDescription: String? {
        switch self {
        case .unusable:
            return "This is not a public key that Wevo can use. Ask the other person to use \"Share Public Key as Contact\" and open the file they send you."
        }
    }
}
