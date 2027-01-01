//
//  ResendProposeToServerUseCase.swift
//  Wevo
//
//  Created on 3/11/26.
//

import Foundation
import os

protocol ResendProposeToServerUseCase {
    func execute(propose: Propose, serverURLs: [String]) async throws
}

enum ResendProposeToServerUseCaseError: Error {
    case invalidServerURL
    case noSignatureFound
}

struct ResendProposeToServerUseCaseImpl {
    let apiClient: ProposeAPIClientProtocol?
    var servers = ProposeServers()

    init(apiClient: ProposeAPIClientProtocol? = nil) {
        self.apiClient = apiClient
    }
}

extension ResendProposeToServerUseCaseImpl: ResendProposeToServerUseCase {
    func execute(propose: Propose, serverURLs: [String]) async throws {
        guard !propose.isReadOnly else { throw ReadOnlyRecordError.cannotVerify }
        guard serverURLs.hasUsableServerURL else {
            throw ResendProposeToServerUseCaseError.invalidServerURL
        }

        // Verify that CreatorSignature exists
        guard !propose.creatorSignature.isEmpty else {
            throw ResendProposeToServerUseCaseError.noSignatureFound
        }

        let client = try apiClient ?? servers.client(urls: serverURLs, for: propose)
        try await client.createPropose(input: .init(propose))

        Logger.propose.info("Resent Propose to server: \(propose.id, privacy: .private)")
    }
}
