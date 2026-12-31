//
//  DissolveProposeUseCaseTests.swift
//  WevoTests
//
//  Created on 3/15/26.
//

import Testing
import Foundation
@testable import Wevo

struct DissolveProposeUseCaseTests {

    private func makePropose(
        id: UUID = UUID(),
        creatorPublicKey: String = testKey("creatorKey"),
        counterpartyPublicKey: String = testKey("counterpartyKey")
    ) -> Propose {
        Propose(
            id: id,
            spaceID: UUID(),
            message: "test",
            creatorPublicKey: creatorPublicKey,
            creatorSignature: "creatorSig",
            counterpartyPublicKey: counterpartyPublicKey,
            counterpartySignSignature: nil,
            createdAt: .now,
            updatedAt: .now
        )
    }

    @Test func testCreatorCanDissolve() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        let proposeID = UUID()
        let identityID = UUID()
        let propose = makePropose(id: proposeID, creatorPublicKey: testKey("creatorKey"))

        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageResult = "dissolveSig"

        let mockRepo = MockProposeRepository()
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])

        #expect(mockAPI.dissolveProposeCalled == true)
        #expect(mockAPI.dissolveProposeProposeID == proposeID)
        #expect(mockAPI.dissolveProposeinput?.publicKey == testKey("creatorKey"))
        #expect(mockAPI.dissolveProposeinput?.signature == "dissolveSig")
    }

    @Test func testCounterpartyCanDissolve() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        let proposeID = UUID()
        let identityID = UUID()
        let propose = makePropose(id: proposeID, counterpartyPublicKey: testKey("counterpartyKey"))

        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Bob", publicKey: testKey("counterpartyKey"))
        mockKeychain.signMessageResult = "dissolveSig"

        let mockRepo = MockProposeRepository()
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])

        #expect(mockAPI.dissolveProposeCalled == true)
        #expect(mockAPI.dissolveProposeProposeID == proposeID)
    }

    @Test func testThirdPartyCannotDissolve() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        let propose = makePropose(creatorPublicKey: testKey("creatorKey"), counterpartyPublicKey: testKey("counterpartyKey"))

        mockKeychain.getIdentityResult = Identity(id: UUID(), nickname: "Eve", publicKey: testKey("unrelatedKey"))

        let mockRepo = MockProposeRepository()
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: DissolveProposeUseCaseError.notParticipant) {
            try await useCase.execute(propose: propose, identityID: UUID(), serverURLs: ["https://example.com"])
        }
        #expect(mockAPI.dissolveProposeCalled == false)
    }

    @Test func testSignatureMessageFormat() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        let proposeID = UUID()
        let identityID = UUID()
        let propose = makePropose(id: proposeID, creatorPublicKey: testKey("creatorKey"))

        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageResult = "sig"

        let mockRepo = MockProposeRepository()
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])

        // Verify v1 message format: "dissolved." + proposeId + contentHash + signerPublicKey + timestamp
        let signedMessage = mockKeychain.signMessageCalledWithMessage ?? ""
        #expect(signedMessage.hasPrefix("dissolved."))
        #expect(signedMessage.contains(proposeID.uuidString))
        #expect(signedMessage.contains(testKey("creatorKey")))  // signerPublicKey embedded in v1 message
    }

    @Test func testLocalOnlyModeWhenServerURLsInvalid() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        let propose = makePropose(creatorPublicKey: testKey("creatorKey"))
        mockKeychain.getIdentityResult = Identity(id: UUID(), nickname: "Alice", publicKey: testKey("creatorKey"))

        let mockRepo = MockProposeRepository()
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: UUID(), serverURLs: ["not a url"])

        #expect(mockRepo.updateCalled == true)
        #expect(mockAPI.dissolveProposeCalled == false)
    }

    @Test func testThrowsWhenGetIdentityFails() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        mockKeychain.getIdentityError = KeychainError.itemNotFound

        let mockRepo = MockProposeRepository()
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: KeychainError.itemNotFound) {
            try await useCase.execute(propose: makePropose(), identityID: UUID(), serverURLs: ["https://example.com"])
        }
    }

    @Test func testThrowsWhenAPIFails() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        let propose = makePropose(creatorPublicKey: testKey("creatorKey"))
        mockKeychain.getIdentityResult = Identity(id: UUID(), nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageResult = "sig"
        mockAPI.dissolveProposeerror = NSError(domain: "API", code: 409)

        let mockRepo = MockProposeRepository()
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: NSError.self) {
            try await useCase.execute(propose: propose, identityID: UUID(), serverURLs: ["https://example.com"])
        }
    }

    @Test func testCreatorDissolveSignatureIsSetLocally() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()
        let mockRepo = MockProposeRepository()
        let identityID = UUID()

        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageResult = "creatorDissolveSig"

        let propose = makePropose(creatorPublicKey: testKey("creatorKey"), counterpartyPublicKey: testKey("counterpartyKey"))
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])

        #expect(mockRepo.updatedPropose?.creatorDissolveSignature == "creatorDissolveSig")
        #expect(mockRepo.updatedPropose?.counterpartyDissolveSignature == nil)
    }

    @Test func testCounterpartyDissolveSignatureIsSetLocally() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()
        let mockRepo = MockProposeRepository()
        let identityID = UUID()

        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Bob", publicKey: testKey("counterpartyKey"))
        mockKeychain.signMessageResult = "counterpartyDissolveSig"

        let propose = makePropose(creatorPublicKey: testKey("creatorKey"), counterpartyPublicKey: testKey("counterpartyKey"))
        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])

        #expect(mockRepo.updatedPropose?.counterpartyDissolveSignature == "counterpartyDissolveSig")
        #expect(mockRepo.updatedPropose?.creatorDissolveSignature == nil)
    }

    @Test func testThrowsWhenSignMessageFails() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()
        let mockRepo = MockProposeRepository()
        let identityID = UUID()

        let propose = makePropose(creatorPublicKey: testKey("creatorKey"))
        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageError = KeychainError.biometricAuthFailed

        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: KeychainError.biometricAuthFailed) {
            try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])
        }
        #expect(mockAPI.dissolveProposeCalled == false)
    }

    @Test func testThrowsWhenProposeIsNotProposed() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()
        let mockRepo = MockProposeRepository()

        let propose = Propose(
            id: UUID(),
            spaceID: UUID(),
            message: "test",
            creatorPublicKey: testKey("creatorKey"),
            creatorSignature: "creatorSig",
            counterpartyPublicKey: testKey("counterpartyKey"),
            counterpartySignSignature: "signedSig",
            createdAt: .now,
            updatedAt: .now
        )

        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: DissolveProposeUseCaseError.statusIsNotProposed) {
            try await useCase.execute(propose: propose, identityID: UUID(), serverURLs: ["https://example.com"])
        }
        #expect(mockAPI.dissolveProposeCalled == false)
    }

    @Test func testThrowsWhenUpdateFails() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()
        let mockRepo = MockProposeRepository()
        let identityID = UUID()

        let propose = makePropose(creatorPublicKey: testKey("creatorKey"))
        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageResult = "sig"
        mockRepo.updateError = NSError(domain: "Test", code: -1)

        let useCase = DissolveProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: NSError.self) {
            try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])
        }
        #expect(mockAPI.dissolveProposeCalled == false)
    }
}
