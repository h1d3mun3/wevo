//
//  ResilientProposeAPIClient.swift
//  Wevo
//

import Foundation

/// Wraps ProposeAPIClient with automatic failover across multiple node URLs.
/// Tries each URL in order; skips to the next on network errors or 5xx responses.
/// 4xx responses (client errors) are thrown immediately without retrying.
///
/// For a suite other than P-256, only the servers that support it are used, for reading too: the 4xx
/// of one that does not would end the search before a server that does.
actor ResilientProposeAPIClient: ProposeAPIClientProtocol {
    private let baseURLs: [URL]
    private let suiteID: SignatureSuiteID
    private let session: URLSession
    private let serverSuites: ServerSuites

    init(
        urls: [String], suiteID: SignatureSuiteID, session: URLSession = .wevoHardened,
        serverSuites: ServerSuites = .shared
    ) {
        self.baseURLs = urls.compactMap { URL(string: $0) }
            .filter { $0.scheme == "https" || $0.scheme == "http" }
        self.suiteID = suiteID
        self.session = session
        self.serverSuites = serverSuites
    }

    func createPropose(input: ProposeAPIClient.CreateProposeInput) async throws {
        try await tryEachNode { try await $0.createPropose(input: input) }
    }

    func signPropose(proposeID: UUID, input: ProposeAPIClient.SignInput) async throws {
        try await tryEachNode { try await $0.signPropose(proposeID: proposeID, input: input) }
    }

    func dissolvePropose(proposeID: UUID, input: ProposeAPIClient.TransitionInput) async throws {
        try await tryEachNode { try await $0.dissolvePropose(proposeID: proposeID, input: input) }
    }

    func honorPropose(proposeID: UUID, input: ProposeAPIClient.TransitionInput) async throws {
        try await tryEachNode { try await $0.honorPropose(proposeID: proposeID, input: input) }
    }

    func partPropose(proposeID: UUID, input: ProposeAPIClient.TransitionInput) async throws {
        try await tryEachNode { try await $0.partPropose(proposeID: proposeID, input: input) }
    }

    func getPropose(proposeID: UUID) async throws -> HashedPropose {
        try await tryEachNode { try await $0.getPropose(proposeID: proposeID) }
    }

    // MARK: - Private

    private func tryEachNode<T>(_ operation: (ProposeAPIClient) async throws -> T) async throws -> T {
        guard !baseURLs.isEmpty else {
            throw ProposeAPIClient.APIError.invalidURL
        }
        var lastError: Error = SuiteNotSupportedByServersError()
        for baseURL in baseURLs {
            if suiteID != .p256V1 {
                do {
                    guard try await serverSuites.supports(suiteID, at: baseURL) else { continue }
                } catch {
                    // It may support the suite, so this is not the same as none doing so.
                    lastError = error
                    continue
                }
            }
            let client = ProposeAPIClient(baseURL: baseURL, session: session)
            do {
                return try await operation(client)
            } catch ProposeAPIClient.APIError.httpError(let code) where (400..<500).contains(code) {
                // Client errors are definitive — don't retry on other nodes
                throw ProposeAPIClient.APIError.httpError(statusCode: code)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}
