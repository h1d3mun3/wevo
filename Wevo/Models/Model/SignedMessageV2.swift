//
//  SignedMessageV2.swift
//  Wevo
//

import CryptoKit
import Foundation

/// The v2 messages that new-suite signatures are computed over ("The v2 signed message layout" in
/// Decision 0008).
///
/// Permanent once released: wevo-space builds the same bytes, and the vectors in
/// `signed-message-v2.json` pin them. Inputs are the values as sent. Anything not in the exact form
/// that the decision gives is rejected here, before a signature is made or checked.
nonisolated enum SignedMessageV2 {
    static let signatureVersion = 2

    enum InvalidInput: Error {
        case contentHash, publicKey, counterparties, timestamp, proposalHash
    }

    static func proposed(
        proposeID: UUID,
        contentHash: String,
        creatorPublicKey: String,
        counterpartyPublicKeys: [String],
        createdAt: String
    ) throws -> Data {
        let creatorKey = try key(creatorPublicKey)
        let counterpartyKeys = try counterpartyPublicKeys.map(key)
        guard counterpartyKeys.allSatisfy({ $0.suiteID == creatorKey.suiteID }) else { throw InvalidInput.publicKey }

        let creator = creatorKey.rawBytes
        let counterparties = counterpartyKeys.map(\.rawBytes)
        guard (1...64).contains(counterparties.count),
              Set(counterparties).count == counterparties.count,
              !counterparties.contains(creator) else {
            throw InvalidInput.counterparties
        }

        var message = header("proposed", suiteID: creatorKey.suiteID)
        message.appendField(bytes(of: proposeID))
        message.appendField(try rawContentHash(fromHex: contentHash))
        message.appendField(creator)
        message.appendField(bigEndian(counterparties.count))
        for key in counterparties.sorted(by: { $0.lexicographicallyPrecedes($1) }) {
            message.appendField(key)
        }
        message.appendField(try timestampBytes(createdAt))
        return message
    }

    /// What every later operation signs in place of the content: the SHA-256 of the complete
    /// `proposed` message.
    static func proposalHash(ofProposed message: Data) -> Data {
        Data(SHA256.hash(data: message))
    }

    static func operation(
        _ verb: SignedMessage.Verb,
        proposeID: UUID,
        proposalHash: Data,
        signerPublicKey: String,
        timestamp: String
    ) throws -> Data {
        guard proposalHash.count == SHA256.byteCount else { throw InvalidInput.proposalHash }

        let signer = try key(signerPublicKey)
        var message = header(verb.rawValue, suiteID: signer.suiteID)
        message.appendField(bytes(of: proposeID))
        message.appendField(proposalHash)
        message.appendField(signer.rawBytes)
        message.appendField(try timestampBytes(timestamp))
        return message
    }

    // MARK: - Fields

    private static func header(_ operation: String, suiteID: SignatureSuiteID) -> Data {
        var data = Data()
        for text in ["wevo", String(signatureVersion), suiteID.rawValue, operation] {
            data.appendField(Data(text.utf8))
        }
        return data
    }

    /// A key and its suite, which the message names. Every suite but `p256-v1` uses this layout.
    static func key(_ publicKey: String) throws -> PublicKeyMaterial {
        guard let key = PublicKeyMaterial(publicKey), key.suiteID != .p256V1 else { throw InvalidInput.publicKey }
        return key
    }

    /// Checks the form `YYYY-MM-DDTHH:MM:SS.sssZ`.
    ///
    /// `createdAt` is kept as a `Date`, so a string must come back identical after parsing and
    /// rendering. That also rejects impossible dates, which the parser moves to a real one.
    static func isValidTimestamp(_ string: String) -> Bool {
        // The parser also reads years of five digits, hence the length.
        guard string.utf8.count == 24, let date = ProposeAPIClient.iso8601Date(from: string) else { return false }
        return string.utf8.elementsEqual(ProposeAPIClient.iso8601String(from: date).utf8)
    }

    private static func timestampBytes(_ string: String) throws -> Data {
        guard isValidTimestamp(string) else { throw InvalidInput.timestamp }
        return Data(string.utf8)
    }

    private static func rawContentHash(fromHex hex: String) throws -> Data {
        func value(_ digit: UInt8) throws -> UInt8 {
            switch digit {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): digit - UInt8(ascii: "0")
            case UInt8(ascii: "a")...UInt8(ascii: "f"): digit - UInt8(ascii: "a") + 10
            default: throw InvalidInput.contentHash
            }
        }
        let digits = Array(hex.utf8)
        guard digits.count == 64 else { throw InvalidInput.contentHash }
        return Data(try stride(from: 0, to: 64, by: 2).map { try value(digits[$0]) << 4 | value(digits[$0 + 1]) })
    }

    private static func bytes(of id: UUID) -> Data {
        withUnsafeBytes(of: id.uuid) { Data($0) }
    }

    fileprivate static func bigEndian(_ count: Int) -> Data {
        withUnsafeBytes(of: UInt32(count).bigEndian) { Data($0) }
    }
}

nonisolated private extension Data {
    /// `F(x)` in the decision: the length as 4 big-endian bytes, then the bytes.
    mutating func appendField(_ field: Data) {
        append(SignedMessageV2.bigEndian(field.count))
        append(field)
    }
}
