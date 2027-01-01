//
//  SignatureSuite.swift
//  Wevo
//

import Foundation

/// One signature scheme: how its keys are made and written, and how it signs and verifies
/// (Decision 0008).
///
/// Use it through `PublicKeyMaterial` and `PrivateKeyMaterial`, which keep a key together with the
/// suite it belongs to.
nonisolated protocol SignatureSuite: Sendable {
    /// Makes a new private key, in the form that is stored.
    func makePrivateKey() throws -> Data

    /// The public key of a stored private key, as the string that is stored, sent and signed.
    /// Throws if the bytes are not a private key of this suite.
    func publicKey(ofPrivateKey privateKey: Data) throws -> String

    /// The raw bytes of a public key string, or nil if it is not a key of this suite.
    func rawPublicKey(from publicKey: String) -> Data?

    /// The signature, in the form that is sent as Base64.
    func signature(for message: Data, privateKey: Data) throws -> Data

    /// False or an error if the signature is malformed.
    func isValidSignature(_ signature: Data, for message: Data, rawPublicKey: Data) throws -> Bool
}

/// The raw values are permanent: from v2 on they are part of what is signed.
nonisolated enum SignatureSuiteID: String, CaseIterable {
    case p256V1 = "p256-v1"
    case mldsa65V1 = "mldsa65-v1"

    var suite: any SignatureSuite {
        switch self {
        case .p256V1: P256SignatureSuite()
        case .mldsa65V1: MLDSA65SignatureSuite()
        }
    }

    /// The suite that a tagged record names, or nil if this version cannot use the record: the suite
    /// is unknown, or one of the keys belongs to another. `p256-v1` is never tagged (Decision 0009).
    init?(tag: String, publicKeys: [String]) {
        let keySuites = publicKeys.map { PublicKeyMaterial($0)?.suiteID.rawValue }
        guard Self.isUsable(tag: tag, keySuites: keySuites) else { return nil }
        self.init(rawValue: tag)
    }

    /// Whether every key belongs to the suite that the tag names. Nil is a key of no known suite.
    /// Apart from `init`, so that it can be tested with more suites than there are.
    static func isUsable(tag: String, keySuites: [String?]) -> Bool {
        tag != p256V1.rawValue && keySuites.allSatisfy { $0 == tag }
    }
}
