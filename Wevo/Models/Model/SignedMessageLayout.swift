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
    /// `SignedMessageV2`, for the keys of any one later suite.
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
            guard participantPublicKeys.allSatisfy(PublicKeyMaterial.isP256Key) else { throw Unsupported.versionDoesNotFitKeys }
            self = .v1
        case SignedMessageV2.signatureVersion:
            let suiteIDs = participantPublicKeys.map { PublicKeyMaterial($0)?.suiteID }
            guard Set(suiteIDs).count == 1, !suiteIDs.contains(nil), !suiteIDs.contains(.p256V1) else {
                throw Unsupported.versionDoesNotFitKeys
            }
            self = .v2
        default:
            throw Unsupported.unknownVersion
        }
    }
}

extension Propose {
    var signedMessageLayout: SignedMessageLayout {
        get throws {
            guard !isReadOnly else { throw ReadOnlyRecordError.cannotVerify }
            return try SignedMessageLayout(signatureVersion: signatureVersion, participantPublicKeys: allParticipantPublicKeys)
        }
    }

    /// The suite that a server has to support to hold this propose.
    ///
    /// The version is that of the message layout: v1 is for P-256 keys only, and v2 for every later
    /// suite, so there the creator's key tells which. Never P-256 when that is not clear.
    var signatureSuiteID: SignatureSuiteID {
        get throws {
            switch signatureVersion {
            case 1:
                return .p256V1
            case SignedMessageV2.signatureVersion:
                guard let id = PublicKeyMaterial(creatorPublicKey)?.suiteID, id != .p256V1 else {
                    throw SignedMessageLayout.Unsupported.versionDoesNotFitKeys
                }
                return id
            default:
                throw SignedMessageLayout.Unsupported.unknownVersion
            }
        }
    }

    /// Call before making or checking a v1 message for this propose.
    func requireV1Layout() throws {
        guard try signedMessageLayout == .v1 else { throw SignedMessageLayout.Unsupported.notAvailable }
    }
}
