//
//  ProposeServers.swift
//  Wevo
//

import Foundation

/// Makes the client for a propose. Every use case gets its client here, so the suite that the servers
/// have to support is chosen in one place.
struct ProposeServers {
    var session: URLSession = .wevoHardened
    var serverSuites: ServerSuites = .shared

    func client(urls: [String], for propose: Propose) throws -> ResilientProposeAPIClient {
        ResilientProposeAPIClient(
            urls: urls, suiteID: try propose.signatureSuiteID, session: session, serverSuites: serverSuites
        )
    }
}
