//
//  CurrentModels.swift
//  Wevo
//

/// The newest schema version, whose models the app works with.
///
/// To change a model, add a schema version and a migration stage, then point this at it.
/// Migration code must name a version explicitly, because these names move.
typealias CurrentSchema = SchemaV4

typealias SpaceSwiftData = CurrentSchema.SpaceSwiftData
typealias ProposeSwiftData = CurrentSchema.ProposeSwiftData
typealias ContactSwiftData = CurrentSchema.ContactSwiftData
typealias TaggedPropose = CurrentSchema.TaggedPropose
typealias TaggedContact = CurrentSchema.TaggedContact
