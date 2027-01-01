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
}
