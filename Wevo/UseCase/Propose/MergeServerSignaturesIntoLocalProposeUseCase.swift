//
//  MergeServerSignaturesIntoLocalProposeUseCase.swift
//  Wevo
//
//  Created by hidemune on 3/9/26.
//

import Foundation
import os

enum MergeServerSignaturesIntoLocalProposeUseCaseError: Error {
    /// The server's record is not the same agreement as the local one, so nothing in it may be adopted.
    case conflictingProposeIdentity
}

protocol MergeServerSignaturesIntoLocalProposeUseCase {
    /// Reflect server signatures and timestamps in the local Propose
    /// - Parameters:
    ///   - propose: The target Propose. Its latest stored copy is used
    ///   - serverPropose: Server's HashedPropose containing all signatures and timestamps
    func execute(propose: Propose, serverPropose: HashedPropose) throws
}

struct MergeServerSignaturesIntoLocalProposeUseCaseImpl {
    let proposeRepository: ProposeRepository
    let keychainRepository: KeychainRepository

    init(proposeRepository: ProposeRepository, keychainRepository: KeychainRepository) {
        self.proposeRepository = proposeRepository
        self.keychainRepository = keychainRepository
    }
}

extension MergeServerSignaturesIntoLocalProposeUseCaseImpl: MergeServerSignaturesIntoLocalProposeUseCase {
    func execute(propose: Propose, serverPropose: HashedPropose) throws {
        let localPropose = try proposeRepository.fetchLatest(of: propose)
        let messages = try ProposeMessages(addingTo: localPropose, verify: keychainRepository.isValidSignature)
        guard localPropose.isSamePropose(as: serverPropose) else {
            throw MergeServerSignaturesIntoLocalProposeUseCaseError.conflictingProposeIdentity
        }
        let counterparty = serverPropose.counterparties.first

        // Signature messages are bound to the LOCAL propose's identity (id, content hash) and the
        // LOCAL participant keys — never anything the server supplies — so a hostile server/MITM
        // cannot substitute keys/content to make forged signatures verify.
        let creatorKey = localPropose.creatorPublicKey
        let cpKey = localPropose.counterpartyPublicKey

        /// Adopts a server-provided signature only when the local slot is empty AND the signature
        /// cryptographically verifies against the local participant key. Otherwise the local value is
        /// kept and the forged/invalid server value is rejected — so unverified server data can never
        /// be persisted or trusted.
        func adopt(localSig: String?, localTs: String?,
                   serverSig: String?, serverTs: String?,
                   verb: SignedMessage.Verb, signerKey: String) -> (String?, String?) {
            guard localSig == nil, let serverSig, let serverTs else { return (localSig, localTs) }
            if let message = try? messages.operation(verb, signerPublicKey: signerKey, timestamp: serverTs),
               keychainRepository.isValidSignature(serverSig, for: message, publicKey: signerKey) {
                return (serverSig, serverTs)
            }
            Logger.propose.warning("Rejected unverified server '\(verb.rawValue, privacy: .public)' signature for \(localPropose.id, privacy: .private)")
            return (localSig, localTs)
        }

        let cpSign = adopt(localSig: localPropose.counterpartySignSignature, localTs: localPropose.counterpartySignTimestamp,
                           serverSig: counterparty?.signSignature, serverTs: counterparty?.signTimestamp, verb: .signed, signerKey: cpKey)
        let cpHonor = adopt(localSig: localPropose.counterpartyHonorSignature, localTs: localPropose.counterpartyHonorTimestamp,
                            serverSig: counterparty?.honorSignature, serverTs: counterparty?.honorTimestamp, verb: .honored, signerKey: cpKey)
        let cpPart = adopt(localSig: localPropose.counterpartyPartSignature, localTs: localPropose.counterpartyPartTimestamp,
                           serverSig: counterparty?.partSignature, serverTs: counterparty?.partTimestamp, verb: .parted, signerKey: cpKey)
        let cpDissolve = adopt(localSig: localPropose.counterpartyDissolveSignature, localTs: localPropose.counterpartyDissolveTimestamp,
                               serverSig: counterparty?.dissolveSignature, serverTs: counterparty?.dissolveTimestamp, verb: .dissolved, signerKey: cpKey)
        let crHonor = adopt(localSig: localPropose.creatorHonorSignature, localTs: localPropose.creatorHonorTimestamp,
                            serverSig: serverPropose.honorCreatorSignature, serverTs: serverPropose.honorCreatorTimestamp, verb: .honored, signerKey: creatorKey)
        let crPart = adopt(localSig: localPropose.creatorPartSignature, localTs: localPropose.creatorPartTimestamp,
                           serverSig: serverPropose.partCreatorSignature, serverTs: serverPropose.partCreatorTimestamp, verb: .parted, signerKey: creatorKey)
        let crDissolve = adopt(localSig: localPropose.creatorDissolveSignature, localTs: localPropose.creatorDissolveTimestamp,
                               serverSig: serverPropose.creatorDissolveSignature, serverTs: serverPropose.creatorDissolveTimestamp, verb: .dissolved, signerKey: creatorKey)

        var updatedPropose = localPropose
        (updatedPropose.counterpartySignSignature, updatedPropose.counterpartySignTimestamp) = cpSign
        (updatedPropose.counterpartyHonorSignature, updatedPropose.counterpartyHonorTimestamp) = cpHonor
        (updatedPropose.counterpartyPartSignature, updatedPropose.counterpartyPartTimestamp) = cpPart
        (updatedPropose.creatorHonorSignature, updatedPropose.creatorHonorTimestamp) = crHonor
        (updatedPropose.creatorPartSignature, updatedPropose.creatorPartTimestamp) = crPart
        (updatedPropose.creatorDissolveSignature, updatedPropose.creatorDissolveTimestamp) = crDissolve
        (updatedPropose.counterpartyDissolveSignature, updatedPropose.counterpartyDissolveTimestamp) = cpDissolve
        updatedPropose.updatedAt = Date()

        try proposeRepository.update(updatedPropose)
        Logger.propose.info("Reflected verified server signatures locally: \(localPropose.id, privacy: .private)")
    }
}
