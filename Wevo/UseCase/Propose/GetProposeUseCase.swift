//
//  GetProposeUseCase.swift
//  Wevo
//

import Foundation

protocol GetProposeUseCase {
    /// The stored copy of `propose`, which may have changed since it was read.
    func execute(_ propose: Propose) throws -> Propose
}

struct GetProposeUseCaseImpl {
    let proposeRepository: ProposeRepository

    init(proposeRepository: ProposeRepository) {
        self.proposeRepository = proposeRepository
    }
}

extension GetProposeUseCaseImpl: GetProposeUseCase {
    func execute(_ propose: Propose) throws -> Propose {
        try proposeRepository.fetchLatest(of: propose)
    }
}
