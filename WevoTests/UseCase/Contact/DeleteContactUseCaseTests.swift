//
//  DeleteContactUseCaseTests.swift
//  WevoTests
//
//  Created by hidemune on 3/12/26.
//

import Testing
import Foundation
@testable import Wevo

struct DeleteContactUseCaseTests {
    private let contact = Contact(id: UUID(), nickname: "Alice", publicKey: "key", createdAt: .now)

    @Test func testCallsDeleteWithCorrectID() throws {
        // Arrange
        let mockRepository = MockContactRepository()
        let useCase = DeleteContactUseCaseImpl(contactRepository: mockRepository)

        // Act
        try useCase.execute(contact)

        // Assert
        #expect(mockRepository.deleteCalled == true)
        #expect(mockRepository.deletedID == contact.id)
    }

    @Test func testThrowsWhenRepositoryThrows() throws {
        // Arrange
        let mockRepository = MockContactRepository()
        mockRepository.deleteError = NSError(domain: "Test", code: -1)
        let useCase = DeleteContactUseCaseImpl(contactRepository: mockRepository)

        // Act & Assert
        #expect(throws: NSError.self) {
            try useCase.execute(contact)
        }
    }
}
