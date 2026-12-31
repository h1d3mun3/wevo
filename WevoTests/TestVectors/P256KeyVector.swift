//
//  P256KeyVector.swift
//  WevoTests
//

import Foundation

/// One P-256 key in every form that releases have written or shown, and a signature by it.
///
/// Made with OpenSSL rather than with the app, so the tests notice when a stored or signed format
/// changes even if reading and writing change together.
nonisolated enum P256KeyVector {
    static let privateKey = Data(repeating: 0, count: 31) + [5]
    /// `0x04 || x || y || private key`, which `migrateKey` converts.
    static let x963PrivateKey = Data(base64Encoded: x963Base64)! + privateKey

    private static let x = "UVkLelFRQNLXhMhWCGaP3--Mgv0fW-UkIVVKDcPQM-0"
    private static let y = "4MF9qJBKcn2K4b82v4p5Jg0BLwDU2AiI0dC7RP2hbaQ"

    /// The spelling every release writes.
    static let jwk = #"{"crv":"P-256","kty":"EC","x":"\#(x)","y":"\#(y)"}"#
    /// The public key of the private key 6, for a second participant.
    static let otherJWK = #"{"crv":"P-256","kty":"EC","x":"sBoXKnakYCyS0yQsuJfd4wJMdA3rshW0xrCq6Twikak","y":"6FwQdDI32tVv7A4t-6cDeRwA93Acfha9_XxIU4_Hf-I"}"#
    static let fingerprint = "2D:B9:DD:E2:11:10:DC:9F:1C:8A:EE:68:E7:AD:B4:89"

    /// Every other spelling that releases parse and verify with. They read `x` and `y` and nothing
    /// else, and wevo-space accepted untagged keys until 2.0.1.
    static let otherVerifiableSpellings = [
        #"{"x":"\#(x)","y":"\#(y)"}"#,
        #"{"kty":"EC","x":"\#(x)","y":"\#(y)"}"#,
        #"{"crv":"P-256","x":"\#(x)","y":"\#(y)"}"#,
        #"{ "y": "\#(y)", "x": "\#(x)", "kty": "EC", "crv": "P-256" }"#,
        #"{"alg":"ES256","crv":"P-256","key_ops":["verify"],"kid":"1","kty":"EC","x":"\#(x)","y":"\#(y)"}"#,
        // Standard Base64 with padding.
        #"{"crv":"P-256","kty":"EC","x":"UVkLelFRQNLXhMhWCGaP3++Mgv0fW+UkIVVKDcPQM+0=","y":"\#(y)="}"#,
        // Tags that contradict the coordinates are ignored too.
        #"{"crv":"P-384","kty":"EC","x":"\#(x)","y":"\#(y)"}"#,
        #"{"crv":null,"kty":null,"x":"\#(x)","y":"\#(y)"}"#,
    ]

    /// `x || y`, which every release shows under "Public Key (base64)" for copying.
    static let rawBase64 = "UVkLelFRQNLXhMhWCGaP3++Mgv0fW+UkIVVKDcPQM+3gwX2okEpyfYrhvza/inkmDQEvANTYCIjR0LtE/aFtpA=="
    /// `0x04 || x || y`, the public key format of builds before 1.0.0.
    static let x963Base64 = "BFFZC3pRUUDS14TIVghmj9/vjIL9H1vlJCFVSg3D0DPt4MF9qJBKcn2K4b82v4p5Jg0BLwDU2AiI0dC7RP2hbaQ="

    /// Strings that no release can verify with, although a contact may hold them: the "Public Key"
    /// field of a contact takes any text.
    static let unverifiable = [
        rawBase64,
        x963Base64,
        fingerprint,
        #"{"crv":"P-256","kty":"EC","x":"AAAA","y":"AAAA"}"#,
        #"{"crv":"P-256","kty":"EC","x":"\#(x)"}"#,
        jwk + "extra",
        "",
    ]

    static let message = "Wevo v1 — 約束"
    static let signature = "MEUCIQC1WmgmQ3JNrcs2vLww1ZcDtld4X9B5jF8NIHQYI7fpSgIgLS3tTTe2g2qVuTl4ST8kuMsLYpNJ9d9hYvHx6WB/ugk="
}
