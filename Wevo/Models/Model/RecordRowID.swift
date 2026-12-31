//
//  RecordRowID.swift
//  Wevo
//

import Foundation

/// Tells rows of a list apart. Two records can share an ID when two devices used it for different
/// kinds (Decision 0009), and a list that mixed them up could delete the wrong one.
struct RecordRowID: Hashable {
    let id: UUID
    let isTagged: Bool
}

extension Propose {
    var rowID: RecordRowID { RecordRowID(id: id, isTagged: isTagged) }
}

extension Contact {
    var rowID: RecordRowID { RecordRowID(id: id, isTagged: isTagged) }
}

extension Identity {
    var rowID: RecordRowID { RecordRowID(id: id, isTagged: isTagged) }
}
