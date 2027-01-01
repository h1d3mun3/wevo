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
        case mixedSuites
        /// Not allowed from v2 on.
        case creatorIsCounterparty
        /// The app cannot do this with the layout yet (#154).
        case notAvailable

        var errorDescription: String? {
            switch self {
            case .unknownVersion, .notAvailable:
                return "This Propose uses a signature format that this version of Wevo does not support. Please update the app."
            case .versionDoesNotFitKeys:
                return "The keys of this Propose's participants cannot be used with its signature format."
            case .mixedSuites:
                return "The participants of this Propose have different kinds of keys. Everyone needs the same kind."
            case .creatorIsCounterparty:
                return "The creator of a Propose cannot also be its counterparty."
            }
        }
    }

    /// The creator's key comes first.
    init(signatureVersion: Int, participantPublicKeys keys: [String]) throws {
        guard [1, SignedMessageV2.signatureVersion].contains(signatureVersion) else { throw Unsupported.unknownVersion }

        let suiteIDs = keys.map { PublicKeyMaterial($0)?.suiteID }
        // No version fits such keys. A key of no known suite is left to the checks below.
        guard suiteIDs.contains(nil) || Set(suiteIDs).count == 1 else { throw Unsupported.mixedSuites }

        if signatureVersion == 1 {
            // Accepts more spellings of a key than the suite does.
            guard keys.allSatisfy(PublicKeyMaterial.isP256Key) else { throw Unsupported.versionDoesNotFitKeys }
            self = .v1
        } else {
            guard !suiteIDs.contains(nil), !suiteIDs.contains(.p256V1) else { throw Unsupported.versionDoesNotFitKeys }
            guard !keys.dropFirst().contains(keys[0]) else { throw Unsupported.creatorIsCounterparty }
            self = .v2
        }
    }
}

extension SignatureSuiteID {
    /// The version of the proposes that this suite signs: v2 for every suite but the first.
    nonisolated var signatureVersion: Int {
        self == .p256V1 ? 1 : SignedMessageV2.signatureVersion
    }
}

extension Date {
    /// The instant that a signed message can name: whole milliseconds. So the stored date, the message
    /// and what is sent agree, however a date is rendered later (Decision 0008).
    var roundedToSignedMilliseconds: Date {
        ProposeAPIClient.iso8601Date(from: ProposeAPIClient.iso8601String(from: self)) ?? self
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
}
