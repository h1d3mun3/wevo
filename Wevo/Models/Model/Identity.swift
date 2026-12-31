//
//  Identity.swift
//  Wevo
//
//  Created by hidemune on 3/5/26.
//

import SwiftUI

struct Identity: Identifiable {
    let id: UUID
    let nickname: String
    let publicKey: String // JWK format
    /// Whether this version cannot use the key, so that the identity can only be shown and deleted.
    var isReadOnly = false

    var fingerprintDisplay: String {
        PublicKeyMaterial.fingerprintDisplay(for: publicKey)
    }

    /// Base64-encoded raw representation of the public key
    var publicKeyBase64: String? {
        PublicKeyMaterial(publicKey)?.rawBytes.base64EncodedString()
    }
}
