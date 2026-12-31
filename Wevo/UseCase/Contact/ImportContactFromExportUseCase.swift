//
//  ImportContactFromExportUseCase.swift
//  Wevo
//
//  Created by hidemune on 3/12/26.
//

import Foundation

protocol ImportContactFromExportUseCase {
    func readFromFile(url: URL) throws -> ContactExportData
    func execute(exportData: ContactExportData, nickname: String) throws
}

struct ImportContactFromExportUseCaseImpl: ImportContactFromExportUseCase {
    let contactRepository: ContactRepository

    static let supportedVersion = 1

    func readFromFile(url: URL) throws -> ContactExportData {
        let data = try readImportData(from: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decodeImportData(
            ContactExportData.self, from: data, supportedVersion: Self.supportedVersion, decoder: decoder
        )
        // Validate the untrusted file before it can be stored.
        try requireUsableKey(export)
        return export
    }

    func execute(exportData: ContactExportData, nickname: String) throws {
        try requireUsableKey(exportData)
        let contact = Contact(
            id: UUID(),
            nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            publicKey: exportData.publicKey,
            createdAt: .now
        )
        try contactRepository.create(contact)
    }

    private func requireUsableKey(_ export: ContactExportData) throws {
        guard PublicKeyMaterial.isP256Key(export.publicKey) else {
            throw ImportFileError.unreadable
        }
    }
}
