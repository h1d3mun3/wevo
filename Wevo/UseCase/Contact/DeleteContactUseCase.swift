//
//  DeleteContactUseCase.swift
//  Wevo
//
//  Created by hidemune on 3/12/26.
//

import Foundation

protocol DeleteContactUseCase {
    func execute(_ contact: Contact) throws
}

struct DeleteContactUseCaseImpl {
    let contactRepository: ContactRepository

    init(contactRepository: ContactRepository) {
        self.contactRepository = contactRepository
    }
}

extension DeleteContactUseCaseImpl: DeleteContactUseCase {
    func execute(_ contact: Contact) throws {
        try contactRepository.delete(contact)
    }
}
