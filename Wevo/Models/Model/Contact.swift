//
//  Contact.swift
//  Wevo
//
//  Created by hidemune on 3/12/26.
//

import Foundation

struct Contact: Identifiable {
    let id: UUID
    var nickname: String
    var publicKey: String // JWK format
    let createdAt: Date
    /// Whether this version cannot use the key, so that the contact can only be shown and deleted.
    var isReadOnly = false
    /// Whether it is stored with those of suites other than P-256 (Decision 0009). An ID alone does
    /// not tell the two apart when two devices used the same one.
    var isTagged = false

    var fingerprintDisplay: String {
        PublicKeyMaterial.fingerprintDisplay(for: publicKey)
    }

    /// Base64-encoded raw representation of the public key
    var publicKeyBase64: String? {
        PublicKeyMaterial(publicKey)?.rawBytes.base64EncodedString()
    }
}
