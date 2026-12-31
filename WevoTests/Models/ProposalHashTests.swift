//
//  ProposalHashTests.swift
//  WevoTests
//

import Foundation
import Testing
@testable import Wevo

/// "Same propose" is decided by keys and content hash in v1, and by `proposalHash` in v2.
struct ProposalHashTests {
    private let id = UUID()
    private let createdAt = Date(timeIntervalSince1970: 1_798_535_287.006)
    private let mldsaKeys = SignedMessageV2Vectors.shared.keys.map(\.publicKey)

    private func propose(
        version: Int = 2, id: UUID? = nil, message: String = "message",
        creator: String? = nil, counterparty: String? = nil, createdAt: Date? = nil
    ) -> Propose {
        Propose(
            id: id ?? self.id, spaceID: UUID(), message: message,
            creatorPublicKey: creator ?? mldsaKeys[0], creatorSignature: UUID().uuidString,
            counterpartyPublicKey: counterparty ?? mldsaKeys[1],
            signatureVersion: version, createdAt: createdAt ?? self.createdAt, updatedAt: .now
        )
    }

    private func server(_ propose: Propose, counterparties: [String]? = nil) -> HashedPropose {
        HashedPropose(
            id: propose.id, contentHash: propose.payloadHash,
            creatorPublicKey: propose.creatorPublicKey, creatorSignature: propose.creatorSignature,
            counterparties: (counterparties ?? [propose.counterpartyPublicKey]).map { ProposeCounterparty(publicKey: $0) },
            signatureVersion: propose.signatureVersion, createdAt: propose.createdAt, updatedAt: propose.updatedAt
        )
    }

    /// The content of the vectors is not in the file, so only the server's form can be checked.
    @Test func testServerRecordHashMatchesVectors() throws {
        for vector in SignedMessageV2Vectors.shared.proposes {
            let record = HashedPropose(
                id: try #require(UUID(uuidString: vector.proposeId)), contentHash: vector.contentHash,
                creatorPublicKey: vector.creatorPublicKey, creatorSignature: vector.signature,
                counterparties: vector.counterpartyPublicKeys.map { ProposeCounterparty(publicKey: $0) },
                signatureVersion: 2,
                createdAt: try #require(ProposeAPIClient.iso8601Date(from: vector.createdAt)), updatedAt: .now
            )
            #expect(try record.proposalHash.hexString == vector.proposalHash)
        }
    }

    @Test func testSameV2Propose() throws {
        #expect(try propose().proposalHash == server(propose()).proposalHash)
        #expect(propose().isSamePropose(as: propose()))
        #expect(propose().isSamePropose(as: server(propose())))
    }

    @Test func testAnyDifferenceMakesAnotherV2Propose() {
        let others = [
            propose(id: UUID()),
            propose(message: "other"),
            propose(creator: mldsaKeys[2]),
            propose(counterparty: mldsaKeys[2]),
            // Keys and content hash alone do not see this one.
            propose(createdAt: createdAt.addingTimeInterval(0.001)),
        ]
        for other in others {
            #expect(!propose().isSamePropose(as: other))
            #expect(!propose().isSamePropose(as: server(other)))
        }
        #expect(!propose().isSamePropose(as: server(propose(), counterparties: [mldsaKeys[1], mldsaKeys[2]])))
    }

    @Test func testV1IgnoresCreatedAt() {
        let first = propose(version: 1, creator: testKey("creatorKey"), counterparty: testKey("counterpartyKey"))
        let second = propose(version: 1, creator: testKey("creatorKey"), counterparty: testKey("counterpartyKey"), createdAt: .distantPast)
        #expect(first.isSamePropose(as: second))
        #expect(!first.isSamePropose(as: propose(version: 1, creator: testKey("creatorKey"), counterparty: testKey("otherKey"))))
    }

    @Test func testV1ServerRecordWithMLDSAKeysIsAnotherPropose() {
        let local = propose(version: 1, creator: testKey("creatorKey"), counterparty: testKey("counterpartyKey"))
        let records = [
            server(propose(version: 1, creator: mldsaKeys[0], counterparty: testKey("counterpartyKey"))),
            server(local, counterparties: [mldsaKeys[1]]),
            server(local, counterparties: [testKey("counterpartyKey"), mldsaKeys[1]]),
        ]
        for record in records {
            #expect(!local.isSamePropose(as: record))
        }
        // Which keys and content the record names is still not compared.
        #expect(local.isSamePropose(as: server(propose(version: 1, message: "other", creator: testKey("otherKey"), counterparty: testKey("anotherKey")))))
        #expect(local.isSamePropose(as: server(local, counterparties: [])))
    }
}
