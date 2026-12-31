//
//  ReadOnlyRecordError.swift
//  Wevo
//

import Foundation

/// Why an operation on a read-only record was refused.
///
/// A record is read-only when this version of the app cannot verify it, for example because a later
/// version made it with another suite. It can be shown and deleted, and nothing else (Decision 0009).
enum ReadOnlyRecordError: Error, LocalizedError {
    case cannotVerify

    var errorDescription: String? {
        "This version of Wevo cannot verify this, so it can only be shown or deleted. Updating the app may help."
    }
}
