//
//  SignedMessageLayout.swift
//  Wevo
//

import Foundation

/// The layout of the messages a propose's signatures cover. It follows from `signatureVersion`, and
/// is never guessed or replaced by v1 when that does not fit (Decisions 0005 and 0008).
nonisolated enum SignedMessageLayout {
    /// `SignedMessage`, for P-256 keys only.
    case v1
    /// `SignedMessageV2`, for ML-DSA-65 keys only.
    case v2

    enum Unsupported: Error, LocalizedError {
        case unknownVersion
        /// The version does not go with the suite of every participant.
        case versionDoesNotFitKeys
        /// The app cannot make or check signatures in this layout yet (#154).
        case notAvailable

        var errorDescription: String? {
            switch self {
            case .unknownVersion, .notAvailable:
                return "This Propose uses a signature format that this version of Wevo does not support. Please update the app."
            case .versionDoesNotFitKeys:
                return "The keys of this Propose's participants cannot be used with its signature format."
            }
        }
    }

    init(signatureVersion: Int, participantPublicKeys: [String]) throws {
        switch signatureVersion {
        case 1:
            guard participantPublicKeys.allSatisfy(Self.isP256Key) else { throw Unsupported.versionDoesNotFitKeys }
            self = .v1
        case SignedMessageV2.signatureVersion:
            guard participantPublicKeys.allSatisfy({ (try? SignedMessageV2.rawPublicKey(fromJWK: $0)) != nil }) else {
                throw Unsupported.versionDoesNotFitKeys
            }
            self = .v2
        default:
            throw Unsupported.unknownVersion
        }
    }

    /// Whether v1 signatures by this key can be verified. The key's suite says so in every spelling
    /// that releases accept, and it ignores `kty`, so a key that calls itself ML-DSA is refused here.
    private static func isP256Key(_ jwk: String) -> Bool {
        struct Fields: Decodable { let kty: String }
        let keyType = (try? JSONDecoder().decode(Fields.self, from: Data(jwk.utf8)))?.kty
        return PublicKeyMaterial(jwk)?.suiteID == .p256V1 && keyType != "AKP"
    }
}

extension Propose {
    var signedMessageLayout: SignedMessageLayout {
        get throws {
            try SignedMessageLayout(signatureVersion: signatureVersion, participantPublicKeys: allParticipantPublicKeys)
        }
    }

    /// Call before making or checking a v1 message for this propose.
    func requireV1Layout() throws {
        guard try signedMessageLayout == .v1 else { throw SignedMessageLayout.Unsupported.notAvailable }
    }
}
