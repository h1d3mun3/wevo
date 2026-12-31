//
//  DeleteProposeUseCaseTests.swift
//  WevoTests
//
//  Created by hidemune on 3/10/26.
//

import Testing
import Foundation
@testable import Wevo

struct DeleteProposeUseCaseTests {
    private let propose = Propose(
            id: UUID(), spaceID: UUID(), message: "message", creatorPublicKey: "creator", creatorSignature: "sig",
            counterpartyPublicKey: "counterparty", createdAt: .now, updatedAt: .now
        )

    @Test func testCallsDeleteWithCorrectID() async throws {
        // Arrange
        let mockRepository = MockProposeRepository()
        let useCase = DeleteProposeUseCaseImpl(proposeRepository: mockRepository)

        // Act
        try useCase.execute(propose)

        // Assert
        #expect(mockRepository.deleteCalled == true)
        #expect(mockRepository.deletedID == propose.id)
    }

    @Test func testThrowsWhenRepositoryThrows() async throws {
        // Arrange
        let mockRepository = MockProposeRepository()
        mockRepository.deleteError = NSError(domain: "Test", code: -1)
        let useCase = DeleteProposeUseCaseImpl(proposeRepository: mockRepository)

        // Act & Assert
        #expect(throws: NSError.self) {
            try useCase.execute(propose)
        }
    }
}
