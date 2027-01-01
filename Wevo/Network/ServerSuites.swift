//
//  ServerSuites.swift
//  Wevo
//

import Foundation

/// The signature suites that each server supports, as its `/info` says.
///
/// Answers are kept for a short time, and requests for the same server are shared: a list asks about
/// every propose at once, and a server allows 60 requests per minute. Only asked about suites other
/// than P-256, which every server supports.
actor ServerSuites {
    static let shared = ServerSuites()

    private let session: URLSession
    private let lifetime: Duration
    private var answers: [URL: (suites: Set<String>, time: ContinuousClock.Instant)] = [:]
    private var requests: [URL: Task<Set<String>, Error>] = [:]

    init(session: URLSession = .wevoHardened, lifetime: Duration = .seconds(300)) {
        self.session = session
        self.lifetime = lifetime
    }

    /// Throws if the server gave no answer, which does not mean that it lacks the suite.
    func supports(_ suiteID: SignatureSuiteID, at baseURL: URL) async throws -> Bool {
        try await suites(at: baseURL).contains(suiteID.rawValue)
    }

    private func suites(at baseURL: URL) async throws -> Set<String> {
        if let answer = answers[baseURL], answer.time.duration(to: .now) < lifetime { return answer.suites }
        if let request = requests[baseURL] { return try await request.value }

        let request = Task { [session] in try await Self.fetch(baseURL, session: session) }
        requests[baseURL] = request
        defer { requests[baseURL] = nil }
        let suites = try await request.value
        answers[baseURL] = (suites, .now)
        return suites
    }

    /// A server that does not name its suites supports P-256 only, as do all that came before this.
    private static func fetch(_ baseURL: URL, session: URLSession) async throws -> Set<String> {
        struct Info: Decodable { let signatureSuites: [String] }

        let (data, response) = try await session.data(from: baseURL.appendingPathComponent("info"))
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 404: return [SignatureSuiteID.p256V1.rawValue]
        case let status?: throw ProposeAPIClient.APIError.httpError(statusCode: status)
        case nil: throw ProposeAPIClient.APIError.invalidResponse
        }
        // Something else answered, such as a proxy or a login page: that says nothing about the server.
        guard (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else {
            throw ProposeAPIClient.APIError.invalidResponse
        }
        let info = try? JSONDecoder().decode(Info.self, from: data)
        return Set(info?.signatureSuites ?? [SignatureSuiteID.p256V1.rawValue])
    }
}

/// Every server answered, and none supports the suite of the propose. Not a failure to reach one.
nonisolated struct SuiteNotSupportedByServersError: LocalizedError {
    var errorDescription: String? {
        "No server of this Space supports the kind of key that this Propose uses, so it is kept on this device only."
    }
}
