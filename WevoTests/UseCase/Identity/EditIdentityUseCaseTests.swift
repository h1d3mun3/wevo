//
//  EditIdentityUseCaseTests.swift
//  WevoTests
//
//  Created by hidemune on 3/10/26.
//

import Testing
import Foundation
@testable import Wevo

struct EditIdentityUseCaseTests {

    private let identity = Identity(id: UUID(), nickname: "Alice", publicKey: "key")

    @Test(arguments: [false, true])
    func testRenamesTheChosenIdentity(isTagged: Bool) throws {
        // Arrange
        let mockRepository = MockKeychainRepository()
        let useCase = EditIdentityUseCaseImpl(keychainRepository: mockRepository)
        let identity = Identity(id: UUID(), nickname: "Alice", publicKey: "key", isTagged: isTagged)

        // Act
        try useCase.execute(identity, newNickname: "Bob")

        // Assert
        #expect(mockRepository.updateNicknameCalled == true)
        #expect(mockRepository.updatedNicknameID == identity.id)
        #expect(mockRepository.updatedNicknameIsTagged == isTagged)
        #expect(mockRepository.updatedNicknameValue == "Bob")
    }

    @Test func testTrimsWhitespaceFromNickname() throws {
        // Arrange
        let mockRepository = MockKeychainRepository()
        let useCase = EditIdentityUseCaseImpl(keychainRepository: mockRepository)

        // Act
        try useCase.execute(identity, newNickname: "  Bob  ")

        // Assert
        #expect(mockRepository.updatedNicknameValue == "Bob")
    }

    @Test func testNicknameAllWhitespaceBecomesEmpty() throws {
        // Arrange
        let mockRepository = MockKeychainRepository()
        let useCase = EditIdentityUseCaseImpl(keychainRepository: mockRepository)

        // Act
        try useCase.execute(identity, newNickname: "   \t\n   ")

        // Assert
        #expect(mockRepository.updatedNicknameValue == "")
    }

    @Test func testThrowsWhenRepositoryThrows() throws {
        // Arrange
        let mockRepository = MockKeychainRepository()
        mockRepository.updateNicknameError = KeychainError.itemNotFound
        let useCase = EditIdentityUseCaseImpl(keychainRepository: mockRepository)

        // Act & Assert
        #expect(throws: KeychainError.itemNotFound) {
            try useCase.execute(identity, newNickname: "NewName")
        }
    }
}
