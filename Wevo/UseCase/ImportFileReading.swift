//
//  ImportFileReading.swift
//  Wevo
//

import Foundation
import os

/// Why a `.wevo-*` document could not be read. Only `newerVersion` asks the user to update: a broken
/// file must not send them looking for an update that would not help.
enum ImportFileError: Error, LocalizedError {
    case tooLarge
    /// The file declares a format version newer than this build supports.
    case newerVersion
    /// Broken, or not a format this build recognizes.
    case unreadable

    var errorDescription: String? {
        switch self {
        case .tooLarge:
            return "The file is too large to import."
        case .newerVersion:
            return "This file was created by a newer version of Wevo. Please update the app, then open the file again. If you no longer have it, get it again from the sender or the device that exported it."
        case .unreadable:
            return "This file cannot be read. It is broken or not a supported format."
        }
    }
}

/// Reads a to-be-imported `.wevo-*` document into memory with an upper size bound, so a malicious
/// or corrupt file cannot exhaust memory. These documents are only some tens of KB in practice.
func readImportData(from url: URL, maxBytes: Int = 1_048_576) throws -> Data {
    if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxBytes {
        throw ImportFileError.tooLarge
    }
    let data: Data
    do {
        data = try Data(contentsOf: url)
    } catch {
        Logger.app.error("Could not read the file to import: \(error, privacy: .private)")
        throw ImportFileError.unreadable
    }
    guard data.count <= maxBytes else { throw ImportFileError.tooLarge }
    return data
}

/// Only the file's version, so it can be read even when the rest of the file cannot be decoded.
private struct ImportVersionHeader: Decodable {
    let version: Int
}

/// Decodes a versioned `.wevo-*` document, checking `version` before anything else: a newer format
/// may not fit today's structure, and must still be reported as newer rather than as broken.
///
/// `suites` are those whose files the caller can read. Whether the content is of the suite that the
/// version stands for is for the caller to check.
func decodeImportData<T: Decodable>(
    _ type: T.Type,
    from data: Data,
    suites: [SignatureSuiteID] = SignatureSuiteID.allCases,
    decoder: JSONDecoder
) throws -> T {
    let supportedVersions = suites.map(\.fileVersion)
    do {
        let version = try JSONDecoder().decode(ImportVersionHeader.self, from: data).version
        guard supportedVersions.contains(version) else {
            throw version > supportedVersions.max() ?? 0 ? ImportFileError.newerVersion : .unreadable
        }
        return try decoder.decode(type, from: data)
    } catch let error as ImportFileError {
        throw error
    } catch {
        Logger.app.error("Could not decode the file to import: \(error, privacy: .private)")
        throw ImportFileError.unreadable
    }
}
