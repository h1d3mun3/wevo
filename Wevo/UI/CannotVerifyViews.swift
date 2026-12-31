//
//  CannotVerifyViews.swift
//  Wevo
//

import SwiftUI

/// Marks a read-only record: one that this version cannot verify (Decision 0009).
struct CannotVerifyLabel: View {
    var body: some View {
        // Not a `Label`: in a list, that indents the text and the row's separator.
        HStack(spacing: 4) {
            Image(systemName: "questionmark.circle")
            Text("Cannot verify")
        }
        .foregroundStyle(.secondary)
    }
}

/// Says why a record on a detail screen cannot be changed.
struct CannotVerifySection: View {
    var body: some View {
        Section {
            CannotVerifyLabel()
            Text(ReadOnlyRecordError.cannotVerify.localizedDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

extension View {
    /// Asks before deleting `items`, for as long as there are any. This version cannot tell what a
    /// read-only record is worth, and deleting it reaches the user's other devices.
    func confirmsDeletion<Item>(of items: Binding<[Item]>, delete: @escaping ([Item]) -> Void) -> some View {
        alert(
            "Delete Without Verifying?",
            isPresented: Binding(
                get: { !items.wrappedValue.isEmpty },
                set: { if !$0 { items.wrappedValue = [] } }
            ),
            presenting: items.wrappedValue
        ) { items in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { delete(items) }
        } message: { _ in
            Text("This version of Wevo cannot verify what you are deleting. It is also deleted from your other devices and cannot be recovered.")
        }
    }
}
