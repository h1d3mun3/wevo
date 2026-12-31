//
//  LenientV2.swift
//  WevoTests
//

import CryptoKit
import Foundation
@testable import Wevo

/// A v2 verifier without any check of its inputs. It must accept the vectors that are rejected by
/// their input: otherwise their signature is bad anyway, and they would not notice a missing check.
enum LenientV2 {
    static func accepts(_ propose: SignedMessageV2Vectors.ProposeVector) throws -> Bool {
        let counterparties = try propose.counterpartyPublicKeys.map(rawKey)
        let v1 = "proposed." + propose.proposeId + propose.contentHash + propose.creatorPublicKey
            + propose.counterpartyPublicKeys.sorted().joined() + propose.createdAt
        // What different missing or wrong checks lead to.
        let messages = [
            try proposed(propose, version: 2, counterparties: counterparties),
            try proposed(propose, version: propose.signatureVersion, counterparties: counterparties),
            try proposed(propose, version: 2, counterparties: Array(Set(counterparties))),
            Data(v1.utf8),
        ]
        return try messages.contains { try isValid(propose.signature, for: $0, publicKey: propose.creatorPublicKey) }
    }

    static func accepts(
        _ transition: SignedMessageV2Vectors.Transition, for propose: SignedMessageV2Vectors.ProposeVector
    ) throws -> Bool {
        let hash = SHA256.hash(data: try proposed(
            propose, version: 2, counterparties: propose.counterpartyPublicKeys.map(rawKey)
        ))
        let message = header(2, transition.operation) + field(bytes(propose.proposeId)) + field(Data(hash))
            + field(try rawKey(transition.signerPublicKey)) + field(Data(transition.timestamp.utf8))
        return try isValid(transition.signature, for: message, publicKey: transition.signerPublicKey)
    }

    private static func proposed(
        _ propose: SignedMessageV2Vectors.ProposeVector, version: Int, counterparties: [Data]
    ) throws -> Data {
        var message = header(version, "proposed") + field(bytes(propose.proposeId)) + field(bytes(propose.contentHash))
        message += field(try rawKey(propose.creatorPublicKey)) + field(length(counterparties.count))
        for key in counterparties.sorted(by: { $0.lexicographicallyPrecedes($1) }) { message += field(key) }
        return message + field(Data(propose.createdAt.utf8))
    }

    private static func isValid(_ signature: String, for message: Data, publicKey: String) throws -> Bool {
        try MLDSA65.PublicKey(rawRepresentation: rawKey(publicKey))
            .isValidSignature(Data(base64Encoded: signature) ?? Data(), for: message)
    }

    /// Any spelling and any kind of key.
    private static func rawKey(_ jwk: String) throws -> Data {
        let fields = try JSONDecoder().decode([String: String].self, from: Data(jwk.utf8))
        return [fields["pub"], fields["x"], fields["y"]].reduce(into: Data()) { raw, part in
            raw += part.flatMap { Data(base64URLEncoded: $0) } ?? Data()
        }
    }

    /// Any length, either case, hyphens skipped.
    private static func bytes(_ hex: String) -> Data {
        let digits = hex.compactMap(\.hexDigitValue)
        return Data(stride(from: 0, to: digits.count - 1, by: 2).map { UInt8(digits[$0] << 4 | digits[$0 + 1]) })
    }

    private static func header(_ version: Int, _ operation: String) -> Data {
        ["wevo", String(version), "mldsa65-v1", operation].reduce(into: Data()) { $0 += field(Data($1.utf8)) }
    }

    private static func field(_ data: Data) -> Data { length(data.count) + data }

    private static func length(_ count: Int) -> Data {
        withUnsafeBytes(of: UInt32(count).bigEndian) { Data($0) }
    }
}
