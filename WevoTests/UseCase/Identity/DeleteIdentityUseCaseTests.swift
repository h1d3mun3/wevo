//
//  DeleteIdentityUseCaseTests.swift
//  WevoTests
//
//  Created by hidemune on 3/10/26.
//

import Testing
import Foundation
@testable import Wevo

struct DeleteIdentityUseCaseTests {

    @Test(arguments: [false, true])
    func testDeletesTheIdentityOfTheSameKind(isTagged: Bool) throws {
        // Arrange
        let mockRepository = MockKeychainRepository()
        let useCase = DeleteIdentityUseCaseImpl(keychainRepository: mockRepository)
        let testID = UUID()

        // Act
        try useCase.execute(Identity(id: testID, nickname: "Me", publicKey: "key", isTagged: isTagged))

        // Assert
        #expect(mockRepository.deleteIdentityKeyCalled == true)
        #expect(mockRepository.deletedIdentityID == testID)
        #expect(mockRepository.deletedIdentityIsTagged == isTagged)
    }

    @Test func testThrowsWhenRepositoryThrows() throws {
        // Arrange
        let mockRepository = MockKeychainRepository()
        mockRepository.deleteIdentityKeyError = KeychainError.itemNotFound
        let useCase = DeleteIdentityUseCaseImpl(keychainRepository: mockRepository)

        // Act & Assert
        #expect(throws: KeychainError.itemNotFound) {
            try useCase.execute(Identity(id: UUID(), nickname: "Me", publicKey: "key"))
        }
    }
}
