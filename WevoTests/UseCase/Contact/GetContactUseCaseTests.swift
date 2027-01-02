//
//  GetContactUseCaseTests.swift
//  WevoTests
//
//  Created by hidemune on 3/12/26.
//

import Testing
import Foundation
@testable import Wevo

struct GetContactUseCaseTests {

    @Test func testReturnsTheStoredCopy() throws {
        // Arrange
        let mockRepository = MockContactRepository()
        let contactID = UUID()
        let known = Contact(id: contactID, nickname: "Old", publicKey: "pk1", createdAt: .now)
        mockRepository.fetchByIDResult = Contact(id: contactID, nickname: "Alice", publicKey: "pk1", createdAt: .now)
        let useCase = GetContactUseCaseImpl(contactRepository: mockRepository)

        // Act
        let result = try useCase.execute(known)

        // Assert
        #expect(mockRepository.fetchByIDCalledWithID == contactID)
        #expect(result.id == contactID)
        #expect(result.nickname == "Alice")
    }

    @Test func testThrowsWhenRepositoryThrows() throws {
        // Arrange
        let mockRepository = MockContactRepository()
        mockRepository.fetchByIDError = NSError(domain: "Test", code: -1)
        let useCase = GetContactUseCaseImpl(contactRepository: mockRepository)

        // Act & Assert
        #expect(throws: NSError.self) {
            try useCase.execute(Contact(id: UUID(), nickname: "Alice", publicKey: "pk1", createdAt: .now))
        }
    }
}
