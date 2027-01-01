//
//  HonorProposeUseCaseTests.swift
//  WevoTests
//
//  Created on 3/15/26.
//

import Testing
import Foundation
@testable import Wevo

struct HonorProposeUseCaseTests {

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
            counterpartySignSignature: "signedSig",
            createdAt: .now,
            updatedAt: .now
        )
    }

    @Test func testHonorCallsAPIWithCorrectProposeID() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        let proposeID = UUID()
        let identityID = UUID()
        let propose = makePropose(id: proposeID, creatorPublicKey: testKey("creatorKey"))

        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageResult = "honorSig"

        let mockRepo = MockProposeRepository()
        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])

        #expect(mockAPI.honorProposeCalled == true)
        #expect(mockAPI.honorProposeProposeID == proposeID)
        #expect(mockAPI.honorProposeinput?.publicKey == testKey("creatorKey"))
        #expect(mockAPI.honorProposeinput?.signature == "honorSig")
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
        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])

        let signedMessage = mockKeychain.signMessageCalledWithMessage ?? ""
        #expect(signedMessage.hasPrefix("honored."))
        #expect(signedMessage.contains(proposeID.uuidString))
        #expect(signedMessage.contains(testKey("creatorKey")))  // signerPublicKey embedded in v1 message
    }

    @Test func testLocalOnlyModeWhenServerURLsInvalid() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        mockKeychain.getIdentityResult = Identity(id: UUID(), nickname: "Alice", publicKey: testKey("creatorKey"))

        let mockRepo = MockProposeRepository()
        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: makePropose(), identityID: UUID(), serverURLs: ["not a url"])

        #expect(mockRepo.updateCalled == true)
        #expect(mockAPI.honorProposeCalled == false)
    }

    @Test func testThrowsWhenGetIdentityFails() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        mockKeychain.getIdentityError = KeychainError.itemNotFound

        let mockRepo = MockProposeRepository()
        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: KeychainError.itemNotFound) {
            try await useCase.execute(propose: makePropose(), identityID: UUID(), serverURLs: ["https://example.com"])
        }
    }

    @Test func testThrowsWhenSignMessageFails() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        mockKeychain.getIdentityResult = Identity(id: UUID(), nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageError = KeychainError.biometricAuthFailed

        let mockRepo = MockProposeRepository()
        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: KeychainError.biometricAuthFailed) {
            try await useCase.execute(propose: makePropose(), identityID: UUID(), serverURLs: ["https://example.com"])
        }
        #expect(mockAPI.honorProposeCalled == false)
    }

    @Test func testThrowsWhenAPIFails() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()

        mockKeychain.getIdentityResult = Identity(id: UUID(), nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageResult = "sig"
        mockAPI.honorProposeerror = NSError(domain: "API", code: 409)

        let mockRepo = MockProposeRepository()
        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: NSError.self) {
            try await useCase.execute(propose: makePropose(), identityID: UUID(), serverURLs: ["https://example.com"])
        }
    }

    @Test func testCreatorHonorSetsCreatorHonorSignature() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()
        let mockRepo = MockProposeRepository()
        let identityID = UUID()

        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageResult = "creatorHonorSig"

        let propose = makePropose(creatorPublicKey: testKey("creatorKey"), counterpartyPublicKey: testKey("counterpartyKey"))
        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])

        #expect(mockRepo.updatedPropose?.creatorHonorSignature == "creatorHonorSig")
        #expect(mockRepo.updatedPropose?.counterpartyHonorSignature == nil)
    }

    @Test func testCounterpartyHonorSetsCounterpartyHonorSignature() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()
        let mockRepo = MockProposeRepository()
        let identityID = UUID()

        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Bob", publicKey: testKey("counterpartyKey"))
        mockKeychain.signMessageResult = "counterpartyHonorSig"

        let propose = makePropose(creatorPublicKey: testKey("creatorKey"), counterpartyPublicKey: testKey("counterpartyKey"))
        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        try await useCase.execute(propose: propose, identityID: identityID, serverURLs: ["https://example.com"])

        #expect(mockRepo.updatedPropose?.counterpartyHonorSignature == "counterpartyHonorSig")
        #expect(mockRepo.updatedPropose?.creatorHonorSignature == nil)
    }

    @Test func testNonParticipantChangesNothing() async {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()
        let mockRepo = MockProposeRepository()
        mockKeychain.getIdentityResult = Identity(id: UUID(), nickname: "Carol", publicKey: testKey("otherKey"))

        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: HonorProposeUseCaseError.notParticipant) {
            try await useCase.execute(propose: makePropose(), identityID: UUID(), serverURLs: ["https://example.com"])
        }
        #expect(mockKeychain.signMessageCalledWithMessage == nil)
        #expect(!mockRepo.updateCalled)
        #expect(!mockAPI.honorProposeCalled)
    }

    @Test func testThrowsWhenProposeIsNotSigned() async throws {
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
            counterpartySignSignature: nil,
            createdAt: .now,
            updatedAt: .now
        )

        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: HonorProposeUseCaseError.statusIsNotSigned) {
            try await useCase.execute(propose: propose, identityID: UUID(), serverURLs: ["https://example.com"])
        }
        #expect(mockAPI.honorProposeCalled == false)
    }

    @Test func testThrowsWhenUpdateFails() async throws {
        let mockKeychain = MockKeychainRepository()
        let mockAPI = MockProposeAPIClient()
        let mockRepo = MockProposeRepository()
        let identityID = UUID()

        mockKeychain.getIdentityResult = Identity(id: identityID, nickname: "Alice", publicKey: testKey("creatorKey"))
        mockKeychain.signMessageResult = "sig"
        mockRepo.updateError = NSError(domain: "Test", code: -1)

        let useCase = HonorProposeUseCaseImpl(keychainRepository: mockKeychain, proposeRepository: mockRepo, apiClient: mockAPI)

        await #expect(throws: NSError.self) {
            try await useCase.execute(propose: makePropose(), identityID: identityID, serverURLs: ["https://example.com"])
        }
        #expect(mockAPI.honorProposeCalled == false)
    }
}
