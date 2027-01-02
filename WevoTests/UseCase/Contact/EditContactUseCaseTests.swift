//
//  EditContactUseCaseTests.swift
//  WevoTests
//
//  Created by hidemune on 3/12/26.
//

import Testing
import Foundation
@testable import Wevo

// MARK: - Mock GetContactUseCase

class MockGetContactUseCase: GetContactUseCase {
    var result: Contact?
    var error: Error?

    func execute(_ contact: Contact) throws -> Contact {
        if let error = error { throw error }
        guard let result = result else {
            throw NSError(domain: "MockGetContactUseCase", code: -1)
        }
        return result
    }
}

// MARK: - Tests

struct EditContactUseCaseTests {

    @Test func testUpdatesContactWithTrimmedValues() throws {
        // Arrange
        let mockRepository = MockContactRepository()
        let mockGetContactUseCase = MockGetContactUseCase()
        let contactID = UUID()
        let createdAt = Date(timeIntervalSince1970: 1000)
        let contact = Contact(id: contactID, nickname: "Alice", publicKey: testKey("oldKey"), createdAt: createdAt)
        mockGetContactUseCase.result = contact

        let useCase = EditContactUseCaseImpl(
            contactRepository: mockRepository,
            getContactUseCase: mockGetContactUseCase
        )

        // Act
        try useCase.execute(contact, nickname: "  Alice Updated  ", publicKey: "  \(testKey("newKey"))  ")

        // Assert
        #expect(mockRepository.updateCalled == true)
        #expect(mockRepository.updatedContact?.nickname == "Alice Updated")
        #expect(mockRepository.updatedContact?.publicKey == testKey("newKey"))
    }

    @Test func testPreservesOriginalMetadata() throws {
        // Arrange
        let mockRepository = MockContactRepository()
        let mockGetContactUseCase = MockGetContactUseCase()
        let contactID = UUID()
        let createdAt = Date(timeIntervalSince1970: 1000)
        let contact = Contact(id: contactID, nickname: "Alice", publicKey: testKey("oldKey"), createdAt: createdAt)
        mockGetContactUseCase.result = contact

        let useCase = EditContactUseCaseImpl(
            contactRepository: mockRepository,
            getContactUseCase: mockGetContactUseCase
        )

        // Act
        try useCase.execute(contact, nickname: "Alice Updated", publicKey: testKey("newKey"))

        // Assert
        #expect(mockRepository.updatedContact?.id == contactID)
        #expect(mockRepository.updatedContact?.createdAt == createdAt)
    }

    @Test func testThrowsWhenGetContactFails() throws {
        // Arrange
        let mockRepository = MockContactRepository()
        let mockGetContactUseCase = MockGetContactUseCase()
        let contact = Contact(id: UUID(), nickname: "Alice", publicKey: testKey("pk"), createdAt: .now)
        mockGetContactUseCase.error = NSError(domain: "Test", code: -1)

        let useCase = EditContactUseCaseImpl(
            contactRepository: mockRepository,
            getContactUseCase: mockGetContactUseCase
        )

        // Act & Assert
        #expect(throws: NSError.self) {
            try useCase.execute(contact, nickname: "Alice", publicKey: testKey("pk"))
        }
    }

    @Test func testThrowsWhenUpdateFails() throws {
        // Arrange
        let mockRepository = MockContactRepository()
        let mockGetContactUseCase = MockGetContactUseCase()
        let contact = Contact(id: UUID(), nickname: "Alice", publicKey: testKey("pk"), createdAt: .now)
        mockGetContactUseCase.result = contact
        mockRepository.updateError = NSError(domain: "Test", code: -1)

        let useCase = EditContactUseCaseImpl(
            contactRepository: mockRepository,
            getContactUseCase: mockGetContactUseCase
        )

        // Act & Assert
        #expect(throws: NSError.self) {
            try useCase.execute(contact, nickname: "Alice Updated", publicKey: testKey("newKey"))
        }
    }
}
