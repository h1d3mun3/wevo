//
//  IdentityDetailView.swift
//  Wevo
//
//  Created by hidemune on 3/6/26.
//

import SwiftUI

// MARK: - Container

struct IdentityDetailView: View {
    let identity: Identity

    @Environment(\.dependencies) private var deps

    var body: some View {
        IdentityDetailContent(
            viewModel: IdentityDetailViewModel(identity: identity, deps: deps)
        )
    }
}

// MARK: - Content

private struct IdentityDetailContent: View {
    @State var viewModel: IdentityDetailViewModel

    @State private var showingPassphrasePrompt = false
    @State private var passphrase = ""
    @State private var confirmPassphrase = ""

    /// Single source of truth: the floor enforced by `IdentityExportCrypto.encrypt`. Keeping the
    /// UI in sync means the Export button and footer never promise a passphrase the crypto rejects.
    private static let minPassphraseLength = IdentityExportCrypto.minPassphraseLength
    private var passphraseValid: Bool {
        passphrase.count >= Self.minPassphraseLength && passphrase == confirmPassphrase
    }

    var body: some View {
        List {
            if viewModel.identity.isReadOnly {
                CannotVerifySection()
            }

            Section("Information") {
                LabeledContent("Nickname", value: viewModel.identity.nickname)
                LabeledContent("ID", value: viewModel.identity.id.uuidString)
                    .font(.system(.caption, design: .monospaced))
            }

            Section("Fingerprint") {
                Text(viewModel.identity.fingerprintDisplay)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)

                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }

            if let base64 = viewModel.identity.publicKeyBase64 {
                Section("Public Key (base64)") {
                    Text(base64)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }

            if !viewModel.identity.isReadOnly {
                Section {
                    Button(action: { viewModel.showingEditSheet = true }) {
                        Label("Edit Nickname", systemImage: "pencil")
                    }
                }

                Section("Share") {
                    Button {
                        passphrase = ""
                        confirmPassphrase = ""
                        showingPassphrasePrompt = true
                    } label: {
                        Label("Export Identity (Encrypted)", systemImage: "square.and.arrow.up")
                    }
                    .disabled(viewModel.isAuthenticating)
                    .alert("Export Error", isPresented: .constant(viewModel.exportError != nil)) {
                        Button("OK", role: .cancel) { viewModel.exportError = nil }
                    } message: {
                        Text(viewModel.exportError ?? "")
                    }
                    if let shareURL = viewModel.shareURL {
                        ShareLink(item: shareURL) {
                            Label("Open Share Sheet", systemImage: "square.and.arrow.up.on.square")
                        }
                    }

                    Button {
                        viewModel.prepareContactExport()
                    } label: {
                        Label("Share Public Key as Contact", systemImage: "person.badge.plus")
                    }
                    .alert("Export Error", isPresented: .constant(viewModel.contactExportError != nil)) {
                        Button("OK", role: .cancel) { viewModel.contactExportError = nil }
                    } message: {
                        Text(viewModel.contactExportError ?? "")
                    }
                    if let contactShareURL = viewModel.contactShareURL {
                        ShareLink(item: contactShareURL) {
                            Label("Open Share Sheet", systemImage: "square.and.arrow.up.on.square")
                        }
                    }
                }
            }
        }
        .navigationTitle("Identity Detail")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .sheet(isPresented: $viewModel.showingEditSheet) {
            EditIdentityView(identity: viewModel.identity)
        }
        .sheet(isPresented: $showingPassphrasePrompt) {
            NavigationStack {
                Form {
                    Section {
                        SecureField("Passphrase", text: $passphrase)
                        SecureField("Confirm passphrase", text: $confirmPassphrase)
                    } footer: {
                        Text("You'll need this passphrase to import the identity elsewhere. At least \(Self.minPassphraseLength) characters. It cannot be recovered if lost.")
                    }
                }
                .navigationTitle("Set Export Passphrase")
#if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
#endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingPassphrasePrompt = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Export") {
                            showingPassphrasePrompt = false
                            Task { await viewModel.authenticateAndExport(passphrase: passphrase) }
                        }
                        .disabled(!passphraseValid)
                    }
                }
            }
#if os(macOS)
            .frame(minWidth: 400, minHeight: 240)
#endif
        }
        .onDisappear {
            viewModel.cleanupExportFile()
        }
    }
}

// MARK: - Preview

#Preview("Identity Detail") {
    NavigationStack {
        IdentityDetailView(identity: Identity(
            id: UUID(),
            nickname: "My Identity",
            publicKey: "SOME PUBLIC KEY"
        ))
    }
}
