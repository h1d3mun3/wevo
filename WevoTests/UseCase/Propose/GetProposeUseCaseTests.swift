//
//  GetProposeUseCaseTests.swift
//  WevoTests
//

import Testing
import Foundation
@testable import Wevo

struct GetProposeUseCaseTests {
    private let testPropose = Propose(
        id: UUID(),
        spaceID: UUID(),
        message: "Test message",
        creatorPublicKey: "creatorKey",
        creatorSignature: "creatorSig",
        counterpartyPublicKey: "counterpartyKey",
        counterpartySignSignature: nil,
        createdAt: .now,
        updatedAt: .now
    )

    @Test func testReturnsProposeFromRepository() throws {
        // Arrange
        let mockRepository = MockProposeRepository()
        mockRepository.fetchByIDResult = testPropose

        let useCase = GetProposeUseCaseImpl(proposeRepository: mockRepository)

        // Act
        let result = try useCase.execute(testPropose)

        // Assert
        #expect(result.id == testPropose.id)
        #expect(result.message == "Test message")
        #expect(mockRepository.fetchByIDCalledWithID == testPropose.id)
    }

    @Test func testThrowsWhenRepositoryThrows() throws {
        // Arrange
        let mockRepository = MockProposeRepository()
        mockRepository.fetchByIDError = NSError(domain: "Test", code: -1)

        let useCase = GetProposeUseCaseImpl(proposeRepository: mockRepository)

        // Act & Assert
        #expect(throws: NSError.self) {
            try useCase.execute(testPropose)
        }
    }

    @Test func testThrowsWhenProposeNotFound() throws {
        // Arrange
        let mockRepository = MockProposeRepository()
        mockRepository.fetchByIDError = ProposeRepositoryError.proposeNotFound(UUID())

        let useCase = GetProposeUseCaseImpl(proposeRepository: mockRepository)

        // Act & Assert
        #expect(throws: ProposeRepositoryError.self) {
            try useCase.execute(testPropose)
        }
    }
}
