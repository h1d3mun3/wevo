//
//  ExportIdentityAsContactUseCase.swift
//  Wevo
//
//  Created by hidemune on 3/12/26.
//

import Foundation

struct UnusablePublicKeyError: Error, LocalizedError {
    var errorDescription: String? {
        "This identity's public key cannot be used, so it was not exported."
    }
}

protocol ExportIdentityAsContactUseCase {
    func execute(identity: Identity) throws -> URL
}

struct ExportIdentityAsContactUseCaseImpl: ExportIdentityAsContactUseCase {
    func execute(identity: Identity) throws -> URL {
        guard !identity.isReadOnly else { throw ReadOnlyRecordError.cannotVerify }
        // No import accepts any other key, so no file is written for one.
        guard let suiteID = PublicKeyMaterial.usableSuiteID(of: identity.publicKey) else {
            throw UnusablePublicKeyError()
        }
        let exportData = ContactExportData(
            version: suiteID.fileVersion,
            publicKey: identity.publicKey,
            exportedAt: Date()
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(exportData)
        let fileName = "contact-\(identity.id.uuidString).wevo-contact"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }
}
