//
//  ProposeAPIClient.swift
//  WevoSpace
//
//  Created on 3/6/26.
//

import Foundation
import CryptoKit
import Synchronization

/// Protocol for ProposeAPIClient (conforms to the new backend API specification)
nonisolated protocol ProposeAPIClientProtocol {
    func createPropose(input: ProposeAPIClient.CreateProposeInput) async throws
    func signPropose(proposeID: UUID, input: ProposeAPIClient.SignInput) async throws
    func dissolvePropose(proposeID: UUID, input: ProposeAPIClient.TransitionInput) async throws
    func honorPropose(proposeID: UUID, input: ProposeAPIClient.TransitionInput) async throws
    func partPropose(proposeID: UUID, input: ProposeAPIClient.TransitionInput) async throws
    func getPropose(proposeID: UUID) async throws -> HashedPropose
}

/// API client for ProposeController (new backend API specification)
actor ProposeAPIClient: ProposeAPIClientProtocol {
    private let baseURL: URL
    private let session: URLSession

    /// ISO8601 formatter, shared because instantiation is expensive and mutex-guarded because
    /// `ISO8601DateFormatter` is not `Sendable`.
    ///
    /// Deliberately NOT replaced with `Date.ISO8601FormatStyle`: the formatter rounds fractional
    /// seconds to the nearest millisecond while `ISO8601FormatStyle` truncates, so the two disagree
    /// on roughly half of all instants. These strings go into signature messages and into the hash
    /// `ImportProposeUseCase.verifyAllSignatures` rebuilds, so any change to the rendering would
    /// invalidate already-issued signatures (Decision 0001).
    private static let iso8601Formatter = Mutex<ISO8601DateFormatter>({
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }())

    /// ISO8601 formatter without fractional seconds (parse-only fallback)
    private static let iso8601FormatterBasic = Mutex<ISO8601DateFormatter>({
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }())

    /// Renders `date` exactly as every signed message and export expects it.
    nonisolated static func iso8601String(from date: Date) -> String {
        iso8601Formatter.withLock { $0.string(from: date) }
    }

    /// Parses an ISO8601 timestamp, with or without fractional seconds.
    nonisolated static func iso8601Date(from string: String) -> Date? {
        iso8601Formatter.withLock { $0.date(from: string) }
            ?? iso8601FormatterBasic.withLock { $0.date(from: string) }
    }

    /// Initializer
    /// - Parameters:
    ///   - baseURL: The server's base URL (e.g. "https://api.example.com")
    ///   - session: Custom URLSession (defaults to the redirect-hardened shared session)
    init(baseURL: URL, session: URLSession = .wevoHardened) {
        self.baseURL = baseURL.appendingPathComponent("v1")
        self.session = session
    }

    // MARK: - DTOs (Data Transfer Objects)

    /// Input data for creating a propose (POST /v1/proposes)
    struct CreateProposeInput: Codable {
        /// UUID string of the Propose
        let proposeId: String
        /// SHA256 hash (lowercase hex)
        let contentHash: String
        /// Creator's public key in JWK format
        let creatorPublicKey: String
        /// Creator's signature (Base64 of what the suite makes: DER for P-256)
        let creatorSignature: String
        /// List of counterparty public keys
        let counterpartyPublicKeys: [String]
        /// Creation timestamp (ISO8601)
        let createdAt: String
        /// Left out for v1, which is what its absence means to a server
        let signatureVersion: Int?
    }

    /// Input data when the Counterparty signs (PATCH /v1/proposes/:id/sign)
    struct SignInput: Codable {
        /// Signer's public key (JWK format)
        let signerPublicKey: String
        /// Signature data (Base64 of what the suite makes: DER for P-256)
        let signature: String
        /// Sign operation timestamp (ISO8601, client-generated and included in the signed message)
        let timestamp: String
    }

    /// Common input data for dissolve / honor / part
    struct TransitionInput: Codable {
        /// Operator's public key (JWK format)
        let publicKey: String
        /// Signature data (Base64 of what the suite makes: DER for P-256)
        let signature: String
        /// Timestamp (ISO8601)
        let timestamp: String
    }

    // MARK: - API Methods

    /// Create a new propose (POST /v1/proposes)
    /// - Parameter input: Input data for the propose
    /// - Throws: APIError
    func createPropose(input: CreateProposeInput) async throws {
        var request = URLRequest(url: baseURL.appendingPathComponent("proposes"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(input)

        let (_, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard httpResponse.statusCode == 201 else {
            throw APIError.httpError(statusCode: httpResponse.statusCode)
        }
    }

    /// Counterparty signs (PATCH /v1/proposes/:id/sign)
    /// - Parameters:
    ///   - proposeID: UUID of the target Propose
    ///   - input: Signature input data
    /// - Throws: APIError
    func signPropose(proposeID: UUID, input: SignInput) async throws {
        let url = baseURL
            .appendingPathComponent("proposes")
            .appendingPathComponent(proposeID.uuidString)
            .appendingPathComponent("sign")

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(input)

        let (_, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard httpResponse.statusCode == 200 else {
            throw APIError.httpError(statusCode: httpResponse.statusCode)
        }
    }

    /// Dissolve a Propose (DELETE /v1/proposes/:id)
    /// - Parameters:
    ///   - proposeID: UUID of the target Propose
    ///   - input: Transition input data (signature required)
    /// - Throws: APIError
    func dissolvePropose(proposeID: UUID, input: TransitionInput) async throws {
        let url = baseURL
            .appendingPathComponent("proposes")
            .appendingPathComponent(proposeID.uuidString)

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(input)

        let (_, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard httpResponse.statusCode == 200 else {
            throw APIError.httpError(statusCode: httpResponse.statusCode)
        }
    }

    /// Honor a Propose (PATCH /v1/proposes/:id/honor)
    /// - Parameters:
    ///   - proposeID: UUID of the target Propose
    ///   - input: Transition input data (signature required)
    /// - Throws: APIError
    func honorPropose(proposeID: UUID, input: TransitionInput) async throws {
        let url = baseURL
            .appendingPathComponent("proposes")
            .appendingPathComponent(proposeID.uuidString)
            .appendingPathComponent("honor")

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(input)

        let (_, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard httpResponse.statusCode == 200 else {
            throw APIError.httpError(statusCode: httpResponse.statusCode)
        }
    }

    /// Part a Propose (PATCH /v1/proposes/:id/part)
    /// - Parameters:
    ///   - proposeID: UUID of the target Propose
    ///   - input: Transition input data (signature required)
    /// - Throws: APIError
    func partPropose(proposeID: UUID, input: TransitionInput) async throws {
        let url = baseURL
            .appendingPathComponent("proposes")
            .appendingPathComponent(proposeID.uuidString)
            .appendingPathComponent("part")

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(input)

        let (_, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard httpResponse.statusCode == 200 else {
            throw APIError.httpError(statusCode: httpResponse.statusCode)
        }
    }

    /// Retrieve propose details by UUID (GET /v1/proposes/:id)
    /// - Parameter proposeID: UUID of the propose
    /// - Returns: Server's Propose response
    /// - Throws: APIError
    func getPropose(proposeID: UUID) async throws -> HashedPropose {
        let url = baseURL
            .appendingPathComponent("proposes")
            .appendingPathComponent(proposeID.uuidString)

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard httpResponse.statusCode == 200 else {
            throw APIError.httpError(statusCode: httpResponse.statusCode)
        }

        let decoder = JSONDecoder()
        // Custom decoding for ISO8601 (supports both with and without fractional seconds)
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let dateString = try container.decode(String.self)
            if let date = ProposeAPIClient.iso8601Date(from: dateString) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Failed to parse ISO8601 date: \(dateString)"
            )
        }

        let propose = try decoder.decode(HashedPropose.self, from: data)
        if propose.signatureVersion == SignedMessageV2.signatureVersion {
            try JSONDecoder().decode(ReceivedCreatedAt.self, from: data).check()
        }
        return propose
    }

    // MARK: - Error Handling

    enum APIError: LocalizedError {
        case invalidURL
        case invalidResponse
        case httpError(statusCode: Int)
        case decodingError(Error)

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "Invalid URL"
            case .invalidResponse:
                return "Invalid response from server"
            case .httpError(let statusCode):
                return "HTTP error: \(statusCode)"
            case .decodingError(let error):
                return "Decoding error: \(error.localizedDescription)"
            }
        }
    }
}

extension ProposeAPIClient.CreateProposeInput {
    init(_ propose: Propose) {
        self.init(
            proposeId: propose.id.uuidString,
            contentHash: propose.payloadHash,
            creatorPublicKey: propose.creatorPublicKey,
            creatorSignature: propose.creatorSignature,
            counterpartyPublicKeys: [propose.counterpartyPublicKey],
            createdAt: ProposeAPIClient.iso8601String(from: propose.createdAt),
            signatureVersion: propose.signatureVersion == 1 ? nil : propose.signatureVersion
        )
    }
}
