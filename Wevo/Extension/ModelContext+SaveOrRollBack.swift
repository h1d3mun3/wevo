//
//  ModelContext+SaveOrRollBack.swift
//  Wevo
//

import SwiftData

extension ModelContext {
    /// Saves, or undoes every unsaved change and throws. Repositories use this instead of `save()`:
    /// they share the main context, so a change left behind by a failed save would be written by the
    /// next save that succeeds.
    ///
    /// Undoing everything is safe as long as each repository method saves its own change before it
    /// returns, so that nobody else's change can be waiting.
    func saveOrRollBack() throws {
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}
