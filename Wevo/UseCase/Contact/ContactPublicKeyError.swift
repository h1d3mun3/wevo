//
//  ContactPublicKeyError.swift
//  Wevo
//

import Foundation

/// Why the text entered as a contact's public key was refused.
enum ContactPublicKeyError: Error, LocalizedError {
    case unusable
    /// A usable key, but not of the suite of the contact's present one.
    case anotherSuite

    var errorDescription: String? {
        switch self {
        case .unusable:
            return "This is not a public key that Wevo can use. Ask the other person to use \"Share Public Key as Contact\" and open the file they send you."
        case .anotherSuite:
            return "This is a different kind of key from the one that this contact has. Add a new contact for it instead."
        }
    }
}
