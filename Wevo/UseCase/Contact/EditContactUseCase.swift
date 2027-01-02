//
//  EditContactUseCase.swift
//  Wevo
//
//  Created by hidemune on 3/12/26.
//

import Foundation

protocol EditContactUseCase {
    func execute(_ contact: Contact, nickname: String, publicKey: String) throws
}

struct EditContactUseCaseImpl {
    let contactRepository: ContactRepository
    let getContactUseCase: GetContactUseCase

    init(contactRepository: ContactRepository, getContactUseCase: GetContactUseCase) {
        self.contactRepository = contactRepository
        self.getContactUseCase = getContactUseCase
    }
}

extension EditContactUseCaseImpl: EditContactUseCase {
    func execute(_ contact: Contact, nickname: String, publicKey: String) throws {
        let contact = try getContactUseCase.execute(contact)
        guard !contact.isReadOnly else { throw ReadOnlyRecordError.cannotVerify }

        // An unchanged key is neither checked nor trimmed: a contact saved before the check existed can
        // still be renamed, and its key goes on matching the stored proposes that name it. The edit view
        // passes the stored text through when only the name changes.
        let trimmedPublicKey = publicKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let isKeyUnchanged = publicKey == contact.publicKey
        guard isKeyUnchanged || PublicKeyMaterial.isP256Key(trimmedPublicKey) else {
            throw ContactPublicKeyError.unusable
        }

        let updated = Contact(
            id: contact.id,
            nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            publicKey: isKeyUnchanged ? contact.publicKey : trimmedPublicKey,
            createdAt: contact.createdAt,
            isTagged: contact.isTagged
        )
        try contactRepository.update(updated)
    }
}
