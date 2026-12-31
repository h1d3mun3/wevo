//
//  P256PublicKey+JWK.swift
//  Wevo
//

import CryptoKit
import Foundation

nonisolated private struct JWKPublicKeyFields: Decodable {
    let x: String
    let y: String
}

nonisolated extension P256.Signing.PublicKey {
    /// Converts a P-256 public key to a JWK JSON string
    var jwkString: String {
        let raw = rawRepresentation // 64 bytes: x (32) + y (32)
        let x = raw.prefix(32).base64URLEncodedString()
        let y = raw.suffix(32).base64URLEncodedString()
        return #"{"crv":"P-256","kty":"EC","x":"\#(x)","y":"\#(y)"}"#
    }

    /// Creates a P-256 public key from a JWK JSON string
    static func fromJWKString(_ string: String) -> P256.Signing.PublicKey? {
        guard let jsonData = string.data(using: .utf8),
              let jwk = try? JSONDecoder().decode(JWKPublicKeyFields.self, from: jsonData),
              let xData = Data(base64URLEncoded: jwk.x),
              let yData = Data(base64URLEncoded: jwk.y),
              xData.count == 32, yData.count == 32 else { return nil }
        return try? P256.Signing.PublicKey(rawRepresentation: xData + yData)
    }
}
