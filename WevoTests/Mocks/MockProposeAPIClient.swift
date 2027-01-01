//
//  MockProposeAPIClient.swift
//  WevoTests
//
//  Created on 3/11/26.
//

import Foundation
@testable import Wevo

/// `ProposeAPIClientProtocol` is `nonisolated` (its real implementation is an `actor`), so this
/// mock stays `nonisolated` too rather than picking up the test target's `MainActor` default —
/// matching how the app target opts genuinely non-main-actor types out (see ADR 0007).
nonisolated class MockProposeAPIClient: ProposeAPIClientProtocol {
    // MARK: - createPropose
    var createProposeCalled = false
    var createProposeInput: ProposeAPIClient.CreateProposeInput?
    var createProposeError: Error?

    // MARK: - signPropose
    var signProposeCalled = false
    var signProposeID: UUID?
    var signProposeInput: ProposeAPIClient.SignInput?
    var signProposeError: Error?

    // MARK: - dissolvePropose
    var dissolveProposeCalled = false
    var dissolveProposeProposeID: UUID?
    var dissolveProposeinput: ProposeAPIClient.TransitionInput?
    var dissolveProposeerror: Error?

    // MARK: - honorPropose
    var honorProposeCalled = false
    var honorProposeProposeID: UUID?
    var honorProposeinput: ProposeAPIClient.TransitionInput?
    var honorProposeerror: Error?

    // MARK: - partPropose
    var partProposeCalled = false
    var partProposeProposeID: UUID?
    var partProposeinput: ProposeAPIClient.TransitionInput?
    var partProposeerror: Error?

    // MARK: - getPropose
    var getProposeResult: HashedPropose?
    var getProposeError: Error?
    var getProposeCalledWithID: UUID?
    var getProposeCallCount = 0
    /// Runs while a request is in flight.
    var duringGetPropose: (@MainActor () async -> Void)?

    // MARK: - Protocol Implementation

    func createPropose(input: ProposeAPIClient.CreateProposeInput) async throws {
        createProposeCalled = true
        createProposeInput = input

        if let error = createProposeError {
            throw error
        }
    }

    func signPropose(proposeID: UUID, input: ProposeAPIClient.SignInput) async throws {
        signProposeCalled = true
        signProposeID = proposeID
        signProposeInput = input

        if let error = signProposeError {
            throw error
        }
    }

    func dissolvePropose(proposeID: UUID, input: ProposeAPIClient.TransitionInput) async throws {
        dissolveProposeCalled = true
        dissolveProposeProposeID = proposeID
        dissolveProposeinput = input

        if let error = dissolveProposeerror {
            throw error
        }
    }

    func honorPropose(proposeID: UUID, input: ProposeAPIClient.TransitionInput) async throws {
        honorProposeCalled = true
        honorProposeProposeID = proposeID
        honorProposeinput = input

        if let error = honorProposeerror {
            throw error
        }
    }

    func partPropose(proposeID: UUID, input: ProposeAPIClient.TransitionInput) async throws {
        partProposeCalled = true
        partProposeProposeID = proposeID
        partProposeinput = input

        if let error = partProposeerror {
            throw error
        }
    }

    func getPropose(proposeID: UUID) async throws -> HashedPropose {
        getProposeCalledWithID = proposeID
        getProposeCallCount += 1
        await duringGetPropose?()

        if let error = getProposeError {
            throw error
        }
        guard let result = getProposeResult else {
            throw NSError(domain: "MockProposeAPIClient", code: -1, userInfo: [NSLocalizedDescriptionKey: "getProposeResult is not set"])
        }
        return result
    }

}
