//
//  ProposeAPIClientCreatedAtTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// Answers every request with `body`, without a network.
nonisolated private final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var body = Data()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized)
struct ProposeAPIClientCreatedAtTests {
    /// The form of `createdAt` is part of what v2 signs. v1 records keep being read in either form.
    @Test(arguments: [
        (1, "2026-12-29T09:08:07.006Z", true),
        (1, "2026-12-29T09:08:07Z", true),
        (2, "2026-12-29T09:08:07.006Z", true),
        (2, "2026-12-29T09:08:07Z", false),
        (2, "2026-02-30T09:08:07.006Z", false),
        // Refused later for its version, not as broken here.
        (3, "2026-12-29T09:08:07Z", true),
    ])
    func testChecksCreatedAtOfV2(signatureVersion: Int, createdAt: String, accepted: Bool) async throws {
        let id = UUID()
        StubProtocol.body = Data("""
            {"id": "\(id)", "contentHash": "", "creatorPublicKey": "", "creatorSignature": "", "counterparties": [],
             "status": "proposed", "signatureVersion": \(signatureVersion),
             "createdAt": "\(createdAt)", "updatedAt": "2026-12-29T09:08:07Z"}
            """.utf8)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        let client = ProposeAPIClient(
            baseURL: URL(string: "https://example.com")!, session: URLSession(configuration: configuration)
        )

        if accepted {
            #expect(try await client.getPropose(proposeID: id).signatureVersion == signatureVersion)
        } else {
            await #expect(throws: SignedMessageV2.InvalidInput.timestamp) { try await client.getPropose(proposeID: id) }
        }
    }
}
