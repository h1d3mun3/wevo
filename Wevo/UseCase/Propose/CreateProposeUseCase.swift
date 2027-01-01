//
//  CreateProposeUseCase.swift
//  Wevo
//
//  Created by hidemune on 3/9/26.
//

import Foundation
import CryptoKit
import os

protocol CreateProposeUseCase {
    func execute(identityID: UUID, spaceID: UUID, message: String, counterpartyPublicKey: String) async throws
}

struct CreateProposeUseCaseImpl {
    let keychainRepository: KeychainRepository
    let spaceRepository: SpaceRepository
    let proposeRepository: ProposeRepository
    let apiClient: ProposeAPIClientProtocol?
    var servers = ProposeServers()

    init(
        keychainRepository: KeychainRepository, spaceRepository: SpaceRepository, proposeRepository: ProposeRepository,
        apiClient: ProposeAPIClientProtocol? = nil
    ) {
        self.keychainRepository = keychainRepository
        self.spaceRepository = spaceRepository
        self.proposeRepository = proposeRepository
        self.apiClient = apiClient
    }
}

extension CreateProposeUseCaseImpl: CreateProposeUseCase {
    func execute(identityID: UUID, spaceID: UUID, message: String, counterpartyPublicKey: String) async throws {
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)

        let identity = try keychainRepository.getIdentity(id: identityID)
        let space = try spaceRepository.fetch(by: spaceID)

        // The version follows from the creator's key. The counterparty's has to be of the same suite.
        let signatureVersion = PublicKeyMaterial(identity.publicKey)?.suiteID.signatureVersion ?? 1

        // Generate ProposeID and creation timestamp
        let proposeID = UUID()
        let createdAt = signatureVersion == 1 ? Date() : Date().roundedToSignedMilliseconds

        // Calculate contentHash (SHA256)
        let contentHash = trimmedMessage.sha256HashedString

        let signatureMessage = try ProposeMessages(
            signatureVersion: signatureVersion,
            proposeID: proposeID,
            contentHash: contentHash,
            creatorPublicKey: identity.publicKey,
            counterpartyPublicKey: counterpartyPublicKey,
            createdAt: createdAt
        ).proposed

        // Creator signs
        let creatorSignature = try keychainRepository.signMessage(
            signatureMessage,
            withIdentityId: identity.id
        )

        // Create Propose entity (counterpartySignSignature initialized to nil)
        let propose = Propose(
            id: proposeID,
            spaceID: spaceID,
            message: trimmedMessage,
            creatorPublicKey: identity.publicKey,
            creatorSignature: creatorSignature,
            counterpartyPublicKey: counterpartyPublicKey,
            counterpartySignSignature: nil,
            signatureVersion: signatureVersion,
            createdAt: createdAt,
            updatedAt: createdAt
        )

        // Save locally
        try proposeRepository.create(propose, spaceID: space.id)
        Logger.propose.info("Saved Propose locally: \(proposeID, privacy: .private)")
        Logger.propose.debug("Message: \(trimmedMessage, privacy: .private), contentHash: \(contentHash, privacy: .private)")

        // Send to API (only warn if it fails since it's already saved locally)
        guard space.urls.hasUsableServerURL else {
            Logger.propose.warning("No server URLs configured for space")
            return
        }

        do {
            let client = try apiClient ?? servers.client(urls: space.urls, for: propose)
            try await client.createPropose(input: .init(propose))
            Logger.propose.info("Sent Propose to API: \(proposeID, privacy: .private)")
        } catch {
            Logger.propose.warning("Failed to send to API (already saved locally): \(error, privacy: .public)")
        }
    }
}
