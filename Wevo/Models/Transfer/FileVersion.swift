//
//  FileVersion.swift
//  Wevo
//

import Foundation

extension SignatureSuiteID {
    /// The `version` of the propose, contact and identity files that hold content of this suite
    /// (Decision 0008). Permanent once released.
    ///
    /// Every suite has its own, so that a build that does not know it asks the user to update. The
    /// fields are the same in all of them so far: a file names its suite by its version alone.
    nonisolated var fileVersion: Int {
        switch self {
        case .p256V1: 1
        case .mldsa65V1: 2
        }
    }

    nonisolated init?(fileVersion: Int) {
        guard let id = Self.allCases.first(where: { $0.fileVersion == fileVersion }) else { return nil }
        self = id
    }
}

extension Propose {
    /// The version of the file that can hold this propose. Throws the reason if none can.
    var fileVersion: Int {
        get throws {
            let suiteIDs = allParticipantPublicKeys.compactMap { PublicKeyMaterial($0)?.suiteID }
            // Releases let a key be any text (#170), and wrote such a propose too. Importing refuses it
            // when it checks the signatures.
            if signatureVersion == 1, suiteIDs.allSatisfy({ $0 == .p256V1 }) { return SignatureSuiteID.p256V1.fileVersion }
            _ = try signedMessageLayout
            return try signatureSuiteID.fileVersion
        }
    }
}
