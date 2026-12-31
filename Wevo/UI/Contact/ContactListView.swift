//
//  ContactListView.swift
//  Wevo
//
//  Created by hidemune on 3/12/26.
//

import SwiftUI
import os

struct ContactListView: View {
    @Environment(\.dependencies) private var deps

    @State private var contacts: [Contact] = []
    @State private var shouldShowCreateContact = false
    @State private var unverifiedToDelete: [Contact] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(contacts, id: \.rowID) { contact in
                    NavigationLink {
                        ContactDetailView(contact: contact)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(contact.nickname)
                            Text(contact.publicKey)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if contact.isReadOnly {
                                CannotVerifyLabel()
                                    .font(.caption)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    let selected = offsets.map { contacts[$0] }
                    deleteContacts(selected.filter { !$0.isReadOnly })
                    unverifiedToDelete = selected.filter(\.isReadOnly)
                }

                Button(action: { shouldShowCreateContact = true }) {
                    Text("Add Contact")
                }
            }
            .navigationTitle("Contacts")
            .toolbar {
#if os(iOS)
                ToolbarItem(placement: .navigationBarTrailing) {
                    EditButton()
                }
#endif
            }
            .confirmsDeletion(of: $unverifiedToDelete, delete: deleteContacts)
            .task {
                loadContacts()
            }
            .onCloudKitImport {
                loadContacts()
            }
        }
        .sheet(isPresented: $shouldShowCreateContact, onDismiss: loadContacts) {
            CreateContactView()
        }
#if os(macOS)
        .frame(minWidth: 400, minHeight: 500)
#endif
    }

    private func loadContacts() {
        let useCase = GetAllContactsUseCaseImpl(contactRepository: deps.contactRepository)
        do {
            contacts = try useCase.execute()
        } catch {
            Logger.contact.error("Error loading contacts: \(error, privacy: .public)")
            contacts = []
        }
    }

    private func deleteContacts(_ selected: [Contact]) {
        let useCase = DeleteContactUseCaseImpl(contactRepository: deps.contactRepository)
        do {
            for contact in selected {
                try useCase.execute(contact)
            }
            loadContacts()
        } catch {
            Logger.contact.error("Error deleting contact: \(error, privacy: .public)")
        }
    }
}

#Preview {
    ContactListView()
}
