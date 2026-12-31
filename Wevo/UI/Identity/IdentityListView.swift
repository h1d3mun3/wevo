//
//  IdentityListView.swift
//  Wevo
//
//  Created by hidemune on 3/5/26.
//

import SwiftUI
import os

struct IdentityListView: View {
    @Environment(\.dependencies) private var deps

    @State private var shouldShowCreateIdentity = false
    @State private var identities: [Identity] = []
    @State private var deleteIdentityError: String?
    @State private var unverifiedToDelete: [Identity] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(identities, id: \.rowID) { item in
                    NavigationLink {
                        IdentityDetailView(identity: item)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.nickname)
                            if item.isReadOnly {
                                CannotVerifyLabel()
                                    .font(.caption)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    let selected = offsets.map { identities[$0] }
                    deleteIdentities(selected.filter { !$0.isReadOnly })
                    unverifiedToDelete = selected.filter(\.isReadOnly)
                }

                Button(action: { shouldShowCreateIdentity = true }) {
                    Text("Create Identity")
                }
            }
            .navigationTitle("Identity")
            .confirmsDeletion(of: $unverifiedToDelete, delete: deleteIdentities)
            .toolbar {
#if os(iOS)
                ToolbarItem(placement: .navigationBarTrailing) {
                    EditButton()
                }
#endif
            }
            .task {
                await loadIdentities()
            }
        }
        .sheet(isPresented: $shouldShowCreateIdentity, onDismiss: {
            Task {
                await loadIdentities()
            }
        }) {
            CreateIdentityView()
        }
        .alert("Error", isPresented: .init(
            get: { deleteIdentityError != nil },
            set: { if !$0 { deleteIdentityError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteIdentityError ?? "")
        }
#if os(macOS)
        .frame(minWidth: 400, minHeight: 500)
#endif
    }
    
    private func loadIdentities() async {
        let getAllIdentityUseCase = GetAllIdentitiesUseCaseImpl(keychainRepository: deps.keychainRepository)
        do {
            let loadedIdentities = try getAllIdentityUseCase.execute()
            await MainActor.run {
                identities = loadedIdentities
            }
        } catch {
            Logger.identity.error("Error loading identities: \(error, privacy: .public)")
            await MainActor.run {
                identities = []
            }
        }
    }
    
    private func deleteIdentities(_ selected: [Identity]) {
        let deleteIdentityUseCase = DeleteIdentityUseCaseImpl(keychainRepository: deps.keychainRepository)
        Task {
            do {
                for identity in selected {
                    try deleteIdentityUseCase.execute(identity)
                }
                await loadIdentities()
            } catch {
                Logger.identity.error("Error deleting identity: \(error, privacy: .public)")
                await MainActor.run {
                    deleteIdentityError = error.localizedDescription
                }
            }
        }
    }
}

#Preview {
    IdentityListView()
}

#Preview {
    IdentityListView()
}
