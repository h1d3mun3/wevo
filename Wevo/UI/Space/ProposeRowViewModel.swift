//
//  ProposeRowViewModel.swift
//  Wevo
//

import SwiftUI
import os

enum AsyncOperationState: Equatable {
    case idle
    case running
    case succeeded
    case failed(String)
}

@Observable
@MainActor
final class ProposeRowViewModel {
    var propose: Propose
    var space: Space
    private let deps: any DependencyContainer
    private let apiClient: ProposeAPIClientProtocol?

    var shareURL: URL?
    var shareError: String?

    var resendState: AsyncOperationState = .idle
    var serverStatus: ProposeServerStatus = .unknown
    var isCheckingServer = false

    var signState: AsyncOperationState = .idle

    var defaultIdentity: Identity?
    var showProposeDetail = false
    var contactNicknames: [String: String] = [:]

    var pendingServerUpdate: HashedPropose?
    var isApplyingServerUpdate = false

    var honorState: AsyncOperationState = .idle
    var myHonorSigned = false

    var partState: AsyncOperationState = .idle
    var myPartSigned = false

    var dissolveState: AsyncOperationState = .idle

    var pendingLocalResend = false
    var isResendingLocalSignature = false

    var otherParticipantNames: String {
        let myKey = defaultIdentity?.publicKey
        let otherKeys = propose.allParticipantPublicKeys.filter { $0 != myKey }
        if otherKeys.isEmpty { return "..." }
        return otherKeys
            .map { contactNicknames[$0] ?? String($0.prefix(12)) + "..." }
            .joined(separator: ", ")
    }

    /// The default identity, unless this version cannot sign with it.
    var signingIdentity: Identity? {
        defaultIdentity?.isReadOnly == true ? nil : defaultIdentity
    }

    /// The signing identity, if it takes part in this propose.
    var participatingIdentity: Identity? {
        guard let identity = signingIdentity,
              propose.allParticipantPublicKeys.contains(identity.publicKey) else { return nil }
        return identity
    }

    /// Whether to say why Dissolve, Honor and Part are disabled: there is a default identity that can
    /// sign, but it takes no part in this propose.
    var shouldExplainNotParticipating: Bool {
        (shouldShowDissolveButton || shouldShowHonorPartButtons)
            && signingIdentity != nil && participatingIdentity == nil
    }

    var shouldShowSignButton: Bool {
        guard !propose.isReadOnly, let identity = signingIdentity else { return false }
        let canSign = CanSignProposeUseCaseImpl().execute(identity: identity, propose: propose)
        return canSign && pendingServerUpdate == nil && signState != .succeeded
    }

    var shouldShowDissolveButton: Bool {
        !propose.isReadOnly && propose.localStatus == .proposed
    }

    var shouldShowHonorPartButtons: Bool {
        !propose.isReadOnly && propose.localStatus == .signed
    }

    var hasLocallyHonored: Bool {
        hasSignature(creator: propose.creatorHonorSignature, counterparty: propose.counterpartyHonorSignature)
    }

    var hasLocallyParted: Bool {
        hasSignature(creator: propose.creatorPartSignature, counterparty: propose.counterpartyPartSignature)
    }

    /// Whether the default identity's own signature is there. Never for one that does not take part.
    private func hasSignature(creator: String?, counterparty: String?) -> Bool {
        switch defaultIdentity?.publicKey {
        case propose.creatorPublicKey: creator != nil
        case propose.counterpartyPublicKey: counterparty != nil
        default: false
        }
    }

    /// Status for the row's badge: like `localStatus` but every signature is re-verified against the
    /// participant key, so a present-but-invalid signature never shows as a trusted seal. Transition
    /// gating (Sign/Honor/Part buttons) still keys off `localStatus`, which reflects this device's
    /// own local writes.
    var displayStatus: ProposeStatus {
        propose.verifiedLocalStatus(verify: deps.keychainRepository.isValidSignature)
    }

    init(propose: Propose, space: Space, deps: any DependencyContainer, apiClient: ProposeAPIClientProtocol? = nil) {
        self.propose = propose
        self.space = space
        self.deps = deps
        self.apiClient = apiClient
    }

    // MARK: - Actions

    func prepareShare(exportUseCase: ExportProposeUseCase = ExportProposeUseCaseImpl()) {
        do {
            shareURL = try exportUseCase.execute(propose: propose, space: space)
            shareError = nil
        } catch {
            Logger.propose.error("Share export error: \(error.localizedDescription, privacy: .public)")
            shareError = "Failed to prepare share: \(error.localizedDescription)"
        }
    }

    func resendToServer() async {
        await performAction(state: \.resendState, label: "Resend") {
            let useCase = ResendProposeToServerUseCaseImpl()
            try await useCase.execute(propose: propose, serverURLs: space.urls)
            serverStatus = .exists
        }
    }

    func checkServerStatus() async {
        // There is nothing to compare the server's answer with.
        guard !propose.isReadOnly else { return }
        guard !isCheckingServer else { return }
        guard space.urls.hasUsableServerURL else {
            serverStatus = .localOnly
            refreshFromLocalStore()
            return
        }
        isCheckingServer = true
        serverStatus = .checking

        let useCase = CheckProposeServerStatusUseCaseImpl(keychainRepository: deps.keychainRepository, apiClient: apiClient)
        let myPublicKey = defaultIdentity?.publicKey
        let answer: Result<ProposeServerCheckResult, Error>
        do {
            answer = .success(try await useCase.execute(propose: propose, serverURLs: space.urls, myPublicKey: myPublicKey))
        } catch {
            answer = .failure(error)
        }
        isCheckingServer = false

        // The default identity changed while waiting, and the check asked for then was skipped.
        // The answer is about the previous identity, so ask again.
        guard myPublicKey == defaultIdentity?.publicKey else { return await checkServerStatus() }

        switch answer {
        case .success(let result):
            serverStatus = .exists
            pendingServerUpdate = result.pendingServerUpdate
            myHonorSigned = result.myHonorSigned
            myPartSigned = result.myPartSigned
            pendingLocalResend = result.pendingLocalResend
        case .failure(CheckProposeServerStatusUseCaseError.proposeNotFound):
            Logger.propose.info("Propose not found on server: \(self.propose.id, privacy: .private)")
            serverStatus = .notFound
        case .failure(is SuiteNotSupportedByServersError):
            serverStatus = .notSupported
            refreshFromLocalStore()
        case .failure(let error):
            Logger.propose.warning("Server status check error: \(error, privacy: .public)")
            serverStatus = .error(error.localizedDescription)
        }
    }

    /// Takes over an edited space, whose servers and default identity may have changed.
    func updateSpace(_ space: Space) async {
        self.space = space
        shareURL = nil
        // First: the check asks what this identity has signed.
        await loadDefaultIdentity()
        await checkServerStatus()
    }

    func loadDefaultIdentity() async {
        let useCase = GetDefaultIdentityForSpaceUseCaseImpl(keychainRepository: deps.keychainRepository)
        do {
            defaultIdentity = try useCase.execute(space: space)
        } catch {
            Logger.identity.error("Error loading default Identity: \(error, privacy: .public)")
            defaultIdentity = nil
        }
    }

    func loadContactNicknames() {
        let useCase = GetContactNicknamesMapUseCaseImpl(contactRepository: deps.contactRepository)
        do {
            contactNicknames = try useCase.execute()
        } catch {
            Logger.contact.error("Error loading contact nicknames: \(error, privacy: .public)")
        }
    }

    func signPropose(with identity: Identity) async {
        await performAction(state: \.signState, label: "Sign") {
            let useCase = SignProposeUseCaseImpl(
                keychainRepository: deps.keychainRepository,
                proposeRepository: deps.proposeRepository,
                apiClient: apiClient
            )
            do {
                try await allowingUnsupportedServers {
                    try await useCase.execute(propose: propose, identityID: identity.id, serverURLs: space.urls)
                }
            } catch SignProposeUseCaseError.notCounterparty {
                throw ActionError("This identity is not the Counterparty")
            }
            reloadPropose()
            pendingServerUpdate = nil
        }
    }

    func dissolvePropose(with identity: Identity) async {
        await performAction(state: \.dissolveState, label: "Dissolve") {
            let useCase = DissolveProposeUseCaseImpl(
                keychainRepository: deps.keychainRepository,
                proposeRepository: deps.proposeRepository,
                apiClient: apiClient
            )
            try await allowingUnsupportedServers {
                try await useCase.execute(propose: propose, identityID: identity.id, serverURLs: space.urls)
            }
            reloadPropose()
            pendingServerUpdate = nil
        }
    }

    func honorPropose(with identity: Identity) async {
        await performAction(state: \.honorState, label: "Honor") {
            let useCase = HonorProposeUseCaseImpl(
                keychainRepository: deps.keychainRepository,
                proposeRepository: deps.proposeRepository,
                apiClient: apiClient
            )
            try await allowingUnsupportedServers {
                try await useCase.execute(propose: propose, identityID: identity.id, serverURLs: space.urls)
            }
            reloadPropose()
            pendingServerUpdate = nil
            myHonorSigned = true
        }
    }

    func partPropose(with identity: Identity) async {
        await performAction(state: \.partState, label: "Part") {
            let useCase = PartProposeUseCaseImpl(
                keychainRepository: deps.keychainRepository,
                proposeRepository: deps.proposeRepository,
                apiClient: apiClient
            )
            try await allowingUnsupportedServers {
                try await useCase.execute(propose: propose, identityID: identity.id, serverURLs: space.urls)
            }
            reloadPropose()
            pendingServerUpdate = nil
            myPartSigned = true
        }
    }

    // MARK: - Private Helpers

    private struct ActionError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    /// Without a server that can answer, the store is all there is: refresh from it, so that a row
    /// seeded from a stale parent snapshot can't re-enable or mislabel Honor/Part. The banners of an
    /// earlier check go too: they offer to exchange signatures with a server.
    private func refreshFromLocalStore() {
        pendingServerUpdate = nil
        pendingLocalResend = false
        reloadPropose()
        myHonorSigned = hasLocallyHonored
        myPartSigned = hasLocallyParted
    }

    /// The signature is saved before it is sent, so without a server to send it to nothing failed.
    private func allowingUnsupportedServers(_ action: () async throws -> Void) async throws {
        do {
            try await action()
        } catch is SuiteNotSupportedByServersError {
            serverStatus = .notSupported
            // There is no server to resend to. Each action drops the server's update itself.
            pendingLocalResend = false
        }
    }

    private func reloadPropose() {
        if let latest = try? deps.proposeRepository.fetchLatest(of: propose) {
            self.propose = latest
        }
        // The propose content may have changed, so any prepared share export is now stale.
        shareURL = nil
    }

    private func performAction(
        state keyPath: ReferenceWritableKeyPath<ProposeRowViewModel, AsyncOperationState>,
        label: String,
        action: () async throws -> Void
    ) async {
        self[keyPath: keyPath] = .running
        do {
            try await action()
            self[keyPath: keyPath] = .succeeded
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        } catch {
            Logger.propose.error("\(label) error: \(error.localizedDescription, privacy: .public)")
            self[keyPath: keyPath] = .failed(error.localizedDescription)
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
        self[keyPath: keyPath] = .idle
    }

    func resendLocalSignature() async {
        guard let identity = defaultIdentity else { return }
        isResendingLocalSignature = true

        let useCase = ResendMissingLocalSignaturesToServerUseCaseImpl()
        do {
            try await useCase.execute(
                propose: propose,
                identityPublicKey: identity.publicKey,
                serverURLs: space.urls
            )
            isResendingLocalSignature = false
            pendingLocalResend = false
            Logger.propose.info("Resent local signature to server: \(self.propose.id, privacy: .private)")
        } catch {
            Logger.propose.error("Local signature resend error: \(error, privacy: .public)")
            isResendingLocalSignature = false
        }
    }

    func acceptServerPropose(_ serverPropose: HashedPropose) async {
        isApplyingServerUpdate = true

        let useCase = MergeServerSignaturesIntoLocalProposeUseCaseImpl(proposeRepository: deps.proposeRepository, keychainRepository: deps.keychainRepository)
        do {
            try useCase.execute(propose: propose, serverPropose: serverPropose)
            if let latest = try? deps.proposeRepository.fetchLatest(of: propose) {
                self.propose = latest
            }
            // The propose content changed, so any prepared share export is now stale.
            shareURL = nil
            isApplyingServerUpdate = false
            pendingServerUpdate = nil
            Logger.propose.info("Accepted server signatures and reflected them locally")
        } catch {
            Logger.propose.error("Failed to reflect server signatures locally: \(error, privacy: .public)")
            isApplyingServerUpdate = false
        }
    }
}
