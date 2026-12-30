//
//  ImportProposeUseCase.swift
//  Wevo
//

import Foundation
import os

enum ImportProposeUseCaseError: Error, LocalizedError {
    case failedToSave
    case invalidSignature
    /// The imported file's plaintext `message` does not hash to its `payloadHash`. Every signature
    /// binds `payloadHash`, but `message` and `payloadHash` are decoded from the file as
    /// independent fields, so without this check a file whose `message` was rewritten (leaving
    /// `payloadHash` and all signatures intact) would display attacker-chosen content under valid,
    /// honored signatures — and a victim asked to sign it would commit their key to a hash for
    /// content they never saw.
    case contentHashMismatch
    /// The incoming file shares an existing Propose's ID but disagrees on its immutable
    /// identity (creator key, counterparty key, or content hash) — i.e. it is not the same
    /// agreement. Merging it would graft the file's signatures onto the local participants.
    case conflictingProposeIdentity

    var errorDescription: String? {
        switch self {
        case .failedToSave:
            return "The Propose could not be saved. Please open the file again. If you no longer have it, ask the sender to send it again."
        case .invalidSignature:
            return "A signature in this file could not be verified, so the Propose was not imported."
        case .contentHashMismatch:
            return "The message in this file does not match what was signed, so the Propose was not imported."
        case .conflictingProposeIdentity:
            return "This file does not match the existing Propose with the same ID, so it was not imported."
        }
    }
}

protocol ImportProposeUseCase {
    func readFromFile(url: URL) throws -> ProposeExportData
    func execute(propose: Propose, spaceID: UUID) throws
}

struct ImportProposeUseCaseImpl {
    static let supportedVersion = 1

    let proposeRepository: ProposeRepository
    let keychainRepository: KeychainRepository

    init(proposeRepository: ProposeRepository, keychainRepository: KeychainRepository) {
        self.proposeRepository = proposeRepository
        self.keychainRepository = keychainRepository
    }
}

extension ImportProposeUseCaseImpl: ImportProposeUseCase {
    /// Imports a Propose received via AirDrop or file sharing.
    ///
    /// - If no local Propose with the same ID exists, creates a new one in the given space.
    /// - If a local Propose already exists (e.g. the creator receiving back a signed copy),
    ///   merges the incoming signatures into the existing record.
    ///   Local `spaceID` and `message` are always preserved; incoming non-nil fields win for
    ///   all signature fields so that signatures are never lost in either direction.
    func execute(propose: Propose, spaceID: UUID) throws {
        // Bind the displayed content to what the signatures actually commit to. `payloadHash` is the
        // value every signature is computed over, but it is decoded from the file independently of
        // `message`; reject unless the message truly hashes to it, so a tampered `message` can never
        // ride in under otherwise-valid signatures. (See ImportProposeUseCaseError.contentHashMismatch.)
        guard propose.payloadHash == propose.message.sha256HashedString else {
            Logger.propose.warning("Import rejected: message does not match payloadHash \(propose.id, privacy: .private)")
            throw ImportProposeUseCaseError.contentHashMismatch
        }

        // Verify all signatures in the incoming Propose before touching local storage
        try verifyAllSignatures(in: propose)

        if let existing = try? proposeRepository.fetch(by: propose.id) {
            // The participants of a Propose are fixed at creation. `verifyAllSignatures` above
            // only proves the incoming signatures are valid *for the keys in the file*; it does
            // NOT prove they belong to the same agreement. Without this guard, an attacker who
            // knows the Propose ID could craft a file with their OWN keys plus valid
            // "honored/signed/…" signatures, and the merge below — which keeps the local
            // participant keys but adopts the incoming signature fields — would display a forged
            // state transition attributed to the real counterparty. Requiring the participant
            // keys to match means every adopted signature must validate against the REAL
            // participants' keys (the content hash is already bound by the verified creator
            // signature), so only genuine signatures can ever be merged.
            // The content hash is part of a Propose's immutable identity and is bound by the
            // (verified) creator signature. Requiring it to match — not just the participant keys —
            // means the adopted signatures, which each bind `payloadHash`, can only ever belong to
            // this exact agreement, never a same-ID/same-parties file over different content.
            // A v2 propose is compared by its proposalHash, which covers all of this and createdAt.
            guard existing.isSamePropose(as: propose) else {
                throw ImportProposeUseCaseError.conflictingProposeIdentity
            }

            let merged = Propose(
                id: existing.id,
                spaceID: existing.spaceID,
                message: existing.message,
                creatorPublicKey: existing.creatorPublicKey,
                creatorSignature: existing.creatorSignature,
                counterpartyPublicKey: existing.counterpartyPublicKey,
                counterpartySignSignature: propose.counterpartySignSignature ?? existing.counterpartySignSignature,
                counterpartySignTimestamp: propose.counterpartySignTimestamp ?? existing.counterpartySignTimestamp,
                counterpartyHonorSignature: propose.counterpartyHonorSignature ?? existing.counterpartyHonorSignature,
                counterpartyHonorTimestamp: propose.counterpartyHonorTimestamp ?? existing.counterpartyHonorTimestamp,
                counterpartyPartSignature: propose.counterpartyPartSignature ?? existing.counterpartyPartSignature,
                counterpartyPartTimestamp: propose.counterpartyPartTimestamp ?? existing.counterpartyPartTimestamp,
                creatorHonorSignature: propose.creatorHonorSignature ?? existing.creatorHonorSignature,
                creatorHonorTimestamp: propose.creatorHonorTimestamp ?? existing.creatorHonorTimestamp,
                creatorPartSignature: propose.creatorPartSignature ?? existing.creatorPartSignature,
                creatorPartTimestamp: propose.creatorPartTimestamp ?? existing.creatorPartTimestamp,
                creatorDissolveSignature: propose.creatorDissolveSignature ?? existing.creatorDissolveSignature,
                creatorDissolveTimestamp: propose.creatorDissolveTimestamp ?? existing.creatorDissolveTimestamp,
                counterpartyDissolveSignature: propose.counterpartyDissolveSignature ?? existing.counterpartyDissolveSignature,
                counterpartyDissolveTimestamp: propose.counterpartyDissolveTimestamp ?? existing.counterpartyDissolveTimestamp,
                signatureVersion: existing.signatureVersion,
                createdAt: existing.createdAt,
                updatedAt: Date()
            )
            do {
                try proposeRepository.update(merged)
            } catch {
                throw ImportProposeUseCaseError.failedToSave
            }
        } else {
            do {
                try proposeRepository.create(propose, spaceID: spaceID)
            } catch {
                throw ImportProposeUseCaseError.failedToSave
            }
        }
    }

    // MARK: - Signature Verification

    private func verifyAllSignatures(in propose: Propose) throws {
        do {
            try propose.requireV1Layout()
        } catch {
            Logger.propose.warning("Import rejected: \(error, privacy: .public) \(propose.id, privacy: .private)")
            throw error
        }

        // Creator signature (always present — establishes authenticity of the Propose itself)
        let creatorMessage = SignedMessage.proposed(
            proposeID: propose.id,
            contentHash: propose.payloadHash,
            creatorPublicKey: propose.creatorPublicKey,
            counterpartyPublicKeys: [propose.counterpartyPublicKey],
            createdAt: propose.createdAt
        )
        guard verify(propose.creatorSignature, for: creatorMessage, publicKey: propose.creatorPublicKey) else {
            Logger.propose.warning("Import rejected: invalid creator signature \(propose.id, privacy: .private)")
            throw ImportProposeUseCaseError.invalidSignature
        }

        // Counterparty sign signature
        if let sig = propose.counterpartySignSignature {
            guard let timestamp = propose.counterpartySignTimestamp else {
                throw ImportProposeUseCaseError.invalidSignature
            }
            let message = SignedMessage.operation(
                .signed,
                proposeID: propose.id,
                contentHash: propose.payloadHash,
                signerPublicKey: propose.counterpartyPublicKey,
                timestamp: timestamp
            )
            guard verify(sig, for: message, publicKey: propose.counterpartyPublicKey) else {
                Logger.propose.warning("Import rejected: invalid counterparty sign signature \(propose.id, privacy: .private)")
                throw ImportProposeUseCaseError.invalidSignature
            }
        }

        // Counterparty honor signature
        if let sig = propose.counterpartyHonorSignature {
            guard let timestamp = propose.counterpartyHonorTimestamp else {
                throw ImportProposeUseCaseError.invalidSignature
            }
            let message = SignedMessage.operation(
                .honored,
                proposeID: propose.id,
                contentHash: propose.payloadHash,
                signerPublicKey: propose.counterpartyPublicKey,
                timestamp: timestamp
            )
            guard verify(sig, for: message, publicKey: propose.counterpartyPublicKey) else {
                Logger.propose.warning("Import rejected: invalid counterparty honor signature \(propose.id, privacy: .private)")
                throw ImportProposeUseCaseError.invalidSignature
            }
        }

        // Counterparty part signature
        if let sig = propose.counterpartyPartSignature {
            guard let timestamp = propose.counterpartyPartTimestamp else {
                throw ImportProposeUseCaseError.invalidSignature
            }
            let message = SignedMessage.operation(
                .parted,
                proposeID: propose.id,
                contentHash: propose.payloadHash,
                signerPublicKey: propose.counterpartyPublicKey,
                timestamp: timestamp
            )
            guard verify(sig, for: message, publicKey: propose.counterpartyPublicKey) else {
                Logger.propose.warning("Import rejected: invalid counterparty part signature \(propose.id, privacy: .private)")
                throw ImportProposeUseCaseError.invalidSignature
            }
        }

        // Creator honor signature
        if let sig = propose.creatorHonorSignature {
            guard let timestamp = propose.creatorHonorTimestamp else {
                throw ImportProposeUseCaseError.invalidSignature
            }
            let message = SignedMessage.operation(
                .honored,
                proposeID: propose.id,
                contentHash: propose.payloadHash,
                signerPublicKey: propose.creatorPublicKey,
                timestamp: timestamp
            )
            guard verify(sig, for: message, publicKey: propose.creatorPublicKey) else {
                Logger.propose.warning("Import rejected: invalid creator honor signature \(propose.id, privacy: .private)")
                throw ImportProposeUseCaseError.invalidSignature
            }
        }

        // Creator part signature
        if let sig = propose.creatorPartSignature {
            guard let timestamp = propose.creatorPartTimestamp else {
                throw ImportProposeUseCaseError.invalidSignature
            }
            let message = SignedMessage.operation(
                .parted,
                proposeID: propose.id,
                contentHash: propose.payloadHash,
                signerPublicKey: propose.creatorPublicKey,
                timestamp: timestamp
            )
            guard verify(sig, for: message, publicKey: propose.creatorPublicKey) else {
                Logger.propose.warning("Import rejected: invalid creator part signature \(propose.id, privacy: .private)")
                throw ImportProposeUseCaseError.invalidSignature
            }
        }

        // Creator dissolve signature
        if let sig = propose.creatorDissolveSignature {
            guard let timestamp = propose.creatorDissolveTimestamp else {
                throw ImportProposeUseCaseError.invalidSignature
            }
            let message = SignedMessage.operation(
                .dissolved,
                proposeID: propose.id,
                contentHash: propose.payloadHash,
                signerPublicKey: propose.creatorPublicKey,
                timestamp: timestamp
            )
            guard verify(sig, for: message, publicKey: propose.creatorPublicKey) else {
                Logger.propose.warning("Import rejected: invalid creator dissolve signature \(propose.id, privacy: .private)")
                throw ImportProposeUseCaseError.invalidSignature
            }
        }

        // Counterparty dissolve signature
        if let sig = propose.counterpartyDissolveSignature {
            guard let timestamp = propose.counterpartyDissolveTimestamp else {
                throw ImportProposeUseCaseError.invalidSignature
            }
            let message = SignedMessage.operation(
                .dissolved,
                proposeID: propose.id,
                contentHash: propose.payloadHash,
                signerPublicKey: propose.counterpartyPublicKey,
                timestamp: timestamp
            )
            guard verify(sig, for: message, publicKey: propose.counterpartyPublicKey) else {
                Logger.propose.warning("Import rejected: invalid counterparty dissolve signature \(propose.id, privacy: .private)")
                throw ImportProposeUseCaseError.invalidSignature
            }
        }
    }

    func readFromFile(url: URL) throws -> ProposeExportData {
        let jsonData = try readImportData(from: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = ProposeAPIClient.iso8601Date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Cannot parse date: \(string)")
        }
        let exportData = try decodeImportData(
            ProposeExportData.self, from: jsonData, supportedVersion: Self.supportedVersion, decoder: decoder
        )
        if exportData.propose.signatureVersion == SignedMessageV2.signatureVersion {
            struct File: Decodable { let propose: ReceivedCreatedAt }
            do {
                try JSONDecoder().decode(File.self, from: jsonData).propose.check()
            } catch {
                Logger.propose.warning("Import rejected: createdAt is not in the v2 form")
                throw ImportFileError.unreadable
            }
        }
        return exportData
    }

    /// Returns true only if the signature is cryptographically valid. Any error (malformed data etc.) is treated as invalid.
    private func verify(_ signature: String, for message: String, publicKey: String) -> Bool {
        (try? keychainRepository.verifySignature(signature, for: message, withPublicKeyString: publicKey)) == true
    }
}
