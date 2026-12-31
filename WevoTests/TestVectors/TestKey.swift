//
//  TestKey.swift
//  WevoTests
//

import CryptoKit
import Foundation
@testable import Wevo

/// A valid P-256 public key as the app writes it, for tests that do not care which key it is.
/// The same name always gives the same key, and different names give different keys.
nonisolated func testKey(_ name: String) -> String {
    let privateKey = Data(SHA256.hash(data: Data(name.utf8)))
    return try! PrivateKeyMaterial(suiteID: .p256V1, bytes: privateKey).publicKey
}
