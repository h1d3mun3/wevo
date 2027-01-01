//
//  ResilientProposeAPIClientTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// Answers requests by host, without a network, and records them.
nonisolated private final class StubProtocol: URLProtocol {
    enum Server {
        /// The body of `/info`, and the status of every other request.
        case info(String, status: Int = 200)
        case infoStatus(Int, status: Int = 200)
        case unreachable
    }

    nonisolated(unsafe) static var servers: [String: Server] = [:]
    nonisolated(unsafe) static var requests: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let isInfo = url.path == "/info"
        Self.requests.append("\(request.httpMethod!) \(url.host!)\(isInfo ? "/info" : "")")
        switch Self.servers[url.host!]! {
        case .info(let body, let status): respond(isInfo ? 200 : status, body: isInfo ? body : "")
        case .infoStatus(let infoStatus, let status): respond(isInfo ? infoStatus : status, body: "")
        case .unreachable: client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
        }
    }
    override func stopLoading() {}

    private func respond(_ status: Int, body: String) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite(.serialized)
struct ResilientProposeAPIClientTests {
    private static let both = #"{"peers":[],"signatureSuites":["p256-v1","future-v1","mldsa65-v1"]}"#
    private static let p256Only = #"{"peers":[],"signatureSuites":["p256-v1"]}"#
    private let session: URLSession
    private let suites: ServerSuites

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: configuration)
        suites = ServerSuites(session: session)
        StubProtocol.requests = []
    }

    private func client(
        _ servers: KeyValuePairs<String, StubProtocol.Server>, suiteID: SignatureSuiteID = .mldsa65V1
    ) -> ResilientProposeAPIClient {
        StubProtocol.servers = Dictionary(uniqueKeysWithValues: servers.map { ($0.key, $0.value) })
        return ResilientProposeAPIClient(
            urls: servers.map { "https://\($0.key)" }, suiteID: suiteID, session: session, serverSuites: suites
        )
    }

    private func honor(_ client: ResilientProposeAPIClient) async throws {
        try await client.honorPropose(
            proposeID: UUID(), input: .init(publicKey: "key", signature: "sig", timestamp: "timestamp")
        )
    }

    @Test func testP256AsksForNothingElse() async throws {
        try await honor(client(["a": .unreachable, "b": .info(Self.p256Only)], suiteID: .p256V1))
        #expect(StubProtocol.requests == ["PATCH a", "PATCH b"])
    }

    @Test func testSkipsServersWithoutTheSuiteInAnyOrder() async throws {
        try await honor(client(["old": .info(Self.p256Only, status: 400), "new": .info(Self.both)]))
        #expect(StubProtocol.requests == ["GET old/info", "GET new/info", "PATCH new"])

        StubProtocol.requests = []
        try await honor(client(["new2": .info(Self.both), "old2": .info(Self.p256Only, status: 400)]))
        #expect(StubProtocol.requests == ["GET new2/info", "PATCH new2"])
    }

    @Test func testReadsOnlyFromServersWithTheSuite() async {
        let client = client(["old": .info(Self.p256Only, status: 404), "new": .info(Self.both, status: 503)])
        await #expect(throws: ProposeAPIClient.APIError.self) { try await client.getPropose(proposeID: UUID()) }
        #expect(StubProtocol.requests == ["GET old/info", "GET new/info", "GET new"])
    }

    @Test(arguments: [
        #"{"peers":[]}"#, #"{"peers":[],"signatureSuites":null}"#, #"{"signatureSuites":"mldsa65-v1"}"#,
        #"{"signatureSuites":[]}"#, #"{"signatureSuites":["future-v1"]}"#, "{}",
    ])
    func testServerThatDoesNotNameTheSuiteGetsNothing(info: String) async {
        let client = client(["a": .info(info)])
        await #expect(throws: SuiteNotSupportedByServersError.self) { try await honor(client) }
        #expect(StubProtocol.requests == ["GET a/info"])
    }

    @Test func testServerWithoutInfoSupportsP256Only() async {
        let client = client(["a": .infoStatus(404)])
        await #expect(throws: SuiteNotSupportedByServersError.self) { try await honor(client) }
    }

    /// A server that gave no answer may support the suite.
    @Test func testNoAnswerIsNotTheSameAsNoSupport() async throws {
        let notFromAServer = ["<html>Log in</html>", "", "[]", "null", #""mldsa65-v1""#].map { StubProtocol.Server.info($0) }
        for server in [.unreachable, .infoStatus(500), .infoStatus(429)] + notFromAServer {
            for servers in [["x": server, "old": .info(Self.p256Only)], ["old": .info(Self.p256Only), "x": server]]
                as [KeyValuePairs<String, StubProtocol.Server>] {
                let client = client(servers)
                let error = await #expect(throws: (any Error).self) { try await honor(client) }
                #expect(!(error is SuiteNotSupportedByServersError))
            }
            try await honor(client(["x": server, "new": .info(Self.both)]))
        }
    }

    // MARK: - From the use cases

    private func propose(version: Int, keys: [String]? = nil) -> Propose {
        let keys = keys ?? (version == 1
            ? [testKey("alice"), testKey("bob")] : SignedMessageV2Vectors.shared.keys.prefix(2).map(\.publicKey))
        return Propose(
            id: UUID(), spaceID: UUID(), message: "message", creatorPublicKey: keys[0], creatorSignature: "sig",
            counterpartyPublicKey: keys[1], signatureVersion: version, createdAt: .now, updatedAt: .now
        )
    }

    /// Runs a use case whose only server supports P-256 alone, and checks which requests it makes.
    private func expectServerOfSuite(
        version: Int, request: String, _ run: (ProposeServers) async throws -> Void
    ) async {
        StubProtocol.servers = ["old": .info(Self.p256Only, status: 500)]
        StubProtocol.requests = []
        let servers = ProposeServers(session: session, serverSuites: ServerSuites(session: session))
        let error = await #expect(throws: (any Error).self) { try await run(servers) }
        #expect(StubProtocol.requests == [version == 1 ? "\(request) old" : "GET old/info"])
        #expect((error is SuiteNotSupportedByServersError) == (version != 1))
    }

    @Test(arguments: [1, 2])
    func testUseCasesAskForTheSuiteOfThePropose(version: Int) async {
        let propose = propose(version: version), urls = ["https://old"]
        await expectServerOfSuite(version: version, request: "GET") {
            var useCase = CheckProposeServerStatusUseCaseImpl(keychainRepository: MockKeychainRepository())
            useCase.servers = $0
            _ = try await useCase.execute(propose: propose, serverURLs: urls)
        }
        await expectServerOfSuite(version: version, request: "POST") {
            var useCase = ResendProposeToServerUseCaseImpl()
            useCase.servers = $0
            try await useCase.execute(propose: propose, serverURLs: urls)
        }
        await expectServerOfSuite(version: version, request: "GET") {
            var useCase = ResendMissingLocalSignaturesToServerUseCaseImpl()
            useCase.servers = $0
            try await useCase.execute(propose: propose, identityPublicKey: propose.creatorPublicKey, serverURLs: urls)
        }
    }

    /// The signature is saved before it is sent, with either suite.
    @Test(arguments: [1, 2])
    func testSigningUseCasesAskForTheSuiteOfThePropose(version: Int) async throws {
        let vectors = SignedMessageV2Vectors.shared, urls = ["https://old"]
        let keychain: MockKeychainRepository
        if version == 1 {
            keychain = MockKeychainRepository()
            keychain.identity = Identity(id: UUID(), nickname: "Me", publicKey: testKey("bob"))
        } else {
            keychain = try .holding(vectors.keys[1])
        }
        let proposes = MockProposeRepository()
        let proposed = version == 1 ? propose(version: 1) : try vectors.localPropose()
        var signed = proposed
        signed.counterpartySignSignature = vectors.operations[0].signature
        signed.counterpartySignTimestamp = vectors.operations[0].timestamp

        await expectServerOfSuite(version: version, request: "PATCH") {
            var useCase = SignProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
            useCase.servers = $0
            try await useCase.execute(propose: proposed, identity: keychain.identity, serverURLs: urls)
        }
        #expect(proposes.updatedPropose?.localStatus == .signed)
        await expectServerOfSuite(version: version, request: "DELETE") {
            var useCase = DissolveProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
            useCase.servers = $0
            try await useCase.execute(propose: proposed, identity: keychain.identity, serverURLs: urls)
        }
        #expect(proposes.updatedPropose?.localStatus == .dissolved)
        await expectServerOfSuite(version: version, request: "PATCH") {
            var useCase = HonorProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
            useCase.servers = $0
            try await useCase.execute(propose: signed, identity: keychain.identity, serverURLs: urls)
        }
        #expect(proposes.updatedPropose?.counterpartyHonorSignature != nil)
        await expectServerOfSuite(version: version, request: "PATCH") {
            var useCase = PartProposeUseCaseImpl(keychainRepository: keychain, proposeRepository: proposes)
            useCase.servers = $0
            try await useCase.execute(propose: signed, identity: keychain.identity, serverURLs: urls)
        }
        #expect(proposes.updatedPropose?.localStatus == .parted)
    }

    /// Creating succeeds without a server, so only the requests tell.
    @Test(arguments: [1, 2])
    func testCreatingAsksForTheSuiteOfThePropose(version: Int) async throws {
        StubProtocol.servers = ["old": .info(Self.p256Only, status: 500)]
        let spaces = MockSpaceRepository(), proposes = MockProposeRepository()
        spaces.fetchByIDResult = Space(
            id: UUID(), name: "Space", urls: ["https://old"], defaultIdentityID: nil, orderIndex: 0,
            createdAt: .now, updatedAt: .now
        )
        let keychain = try MockKeychainRepository.holding(.make(version == 1 ? .p256V1 : .mldsa65V1))
        var useCase = CreateProposeUseCaseImpl(
            keychainRepository: keychain, spaceRepository: spaces, proposeRepository: proposes
        )
        useCase.servers = ProposeServers(session: session, serverSuites: suites)
        try await useCase.execute(
            identity: keychain.identity, spaceID: UUID(), message: "message",
            counterpartyPublicKey: version == 1 ? testKey("bob") : SignedMessageV2Vectors.shared.keys[1].publicKey
        )
        #expect(proposes.createdPropose?.signatureVersion == version)
        #expect(StubProtocol.requests == [version == 1 ? "POST old" : "GET old/info"])
    }

    @Test func testSuiteOfAPropose() throws {
        #expect(try propose(version: 1).signatureSuiteID == .p256V1)
        // A P-256 propose with a key that cannot be verified goes where it always went.
        #expect(try propose(version: 1, keys: ["unknown", testKey("bob")]).signatureSuiteID == .p256V1)
        #expect(try propose(version: 2).signatureSuiteID == .mldsa65V1)
        for version in [0, 3] {
            #expect(throws: SignedMessageLayout.Unsupported.unknownVersion) { try propose(version: version).signatureSuiteID }
        }
    }

    /// Version 2 is a message layout, not a suite, so only the creator's key tells the suite.
    @Test(arguments: [testKey("alice"), P256KeyVector.rawBase64, "unknown", ""])
    func testVersion2WithoutAKeyOfANewSuiteHasNoSuite(creatorKey: String) {
        let propose = propose(version: 2, keys: [creatorKey, SignedMessageV2Vectors.shared.keys[1].publicKey])
        #expect(throws: SignedMessageLayout.Unsupported.versionDoesNotFitKeys) { try propose.signatureSuiteID }
    }

    // MARK: - Number of requests

    @Test func testAnswerIsKeptAndSharedByRequestsAtTheSameTime() async throws {
        let client = client(["new": .info(Self.both)])
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 { group.addTask { try await honor(client) } }
            try await group.waitForAll()
        }
        try await honor(client)
        #expect(StubProtocol.requests.filter { $0 == "GET new/info" }.count == 1)
        #expect(StubProtocol.requests.filter { $0 == "PATCH new" }.count == 21)
    }

    @Test func testAnswerIsAskedForAgainAfterAWhileAndAfterAFailure() async throws {
        let url = URL(string: "https://a")!
        let shortLived = ServerSuites(session: session, lifetime: .zero)
        StubProtocol.servers = ["a": .info(Self.p256Only)]
        #expect(try await !shortLived.supports(.mldsa65V1, at: url))
        StubProtocol.servers = ["a": .info(Self.both)]
        #expect(try await shortLived.supports(.mldsa65V1, at: url))

        StubProtocol.servers = ["a": .unreachable]
        await #expect(throws: URLError.self) { try await suites.supports(.mldsa65V1, at: url) }
        StubProtocol.servers = ["a": .info("<html>Log in</html>")]
        await #expect(throws: ProposeAPIClient.APIError.self) { try await suites.supports(.mldsa65V1, at: url) }
        StubProtocol.servers = ["a": .info(Self.both)]
        #expect(try await suites.supports(.mldsa65V1, at: url))
    }
}
