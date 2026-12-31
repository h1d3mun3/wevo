// Makes the keys and signatures of the test vectors with CryptoKit. generate.py --sign runs it.
//
// Usage: swift sign.swift <seed, hex>                  prints the public key in Base64
//        swift sign.swift <seed, hex> <message, hex>   prints a signature in Base64
//
// For the public test seeds only. Never pass a real key.

import CryptoKit
import Foundation

func bytes(_ hex: String) -> Data {
    let digits = hex.map { UInt8($0.hexDigitValue!) }
    return Data(stride(from: 0, to: digits.count, by: 2).map { digits[$0] << 4 | digits[$0 + 1] })
}

let arguments = CommandLine.arguments.dropFirst().map(bytes)
let key = try MLDSA65.PrivateKey(seedRepresentation: arguments[0], publicKey: nil)
// No context is given, so it is the empty one that the layout asks for.
let output = arguments.count == 1 ? key.publicKey.rawRepresentation : try key.signature(for: arguments[1])
print(output.base64EncodedString())
