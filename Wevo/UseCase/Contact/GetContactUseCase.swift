//
//  GetContactUseCase.swift
//  Wevo
//
//  Created by hidemune on 3/12/26.
//

import Foundation

protocol GetContactUseCase {
    /// The stored copy of a contact, which may have been changed since.
    func execute(_ contact: Contact) throws -> Contact
}

struct GetContactUseCaseImpl {
    let contactRepository: ContactRepository

    init(contactRepository: ContactRepository) {
        self.contactRepository = contactRepository
    }
}

extension GetContactUseCaseImpl: GetContactUseCase {
    func execute(_ contact: Contact) throws -> Contact {
        try contactRepository.fetchLatest(of: contact)
    }
}
