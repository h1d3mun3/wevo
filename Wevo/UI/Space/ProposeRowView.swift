//
//  ProposeRowView.swift
//  Wevo
//
//  Created by hidemune on 3/10/26.
//

import SwiftUI

// MARK: - Container

struct ProposeRowView: View {
    let propose: Propose
    let space: Space
    let onSigned: () -> Void
    var serverCheckTrigger: UUID = UUID()

    @Environment(\.dependencies) private var deps

    var body: some View {
        ProposeRowContent(
            viewModel: ProposeRowViewModel(propose: propose, space: space, deps: deps),
            propose: propose,
            space: space,
            onSigned: onSigned,
            serverCheckTrigger: serverCheckTrigger
        )
    }
}

// MARK: - Content

private struct ProposeRowContent: View {
    @State var viewModel: ProposeRowViewModel
    let propose: Propose
    let space: Space
    let onSigned: () -> Void
    let serverCheckTrigger: UUID

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header section (message, timestamp, counterparty nickname)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(viewModel.propose.message)
                        .font(.headline)
                        .lineLimit(2)

                    Spacer()

                    Text(viewModel.propose.createdAt, format: .dateTime.month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 4) {
                    Image(systemName: "person.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("To: \(viewModel.otherParticipantNames)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if viewModel.propose.isReadOnly {
                    CannotVerifyLabel()
                        .font(.caption2)
                } else {
                    statusBadge
                }
            }

            if !viewModel.propose.isReadOnly {
                actionBar
            }
            statusMessages

            if let shareError = viewModel.shareError {
                HStack {
                    Image(systemName: "xmark.circle.fill").font(.caption2).foregroundStyle(.red)
                    Text(shareError).font(.caption2).foregroundStyle(.red)
                }
            }

            // Pending local resend banner
            if viewModel.pendingLocalResend {
                PendingLocalResendBannerView(isResending: viewModel.isResendingLocalSignature) {
                    Task { await viewModel.resendLocalSignature() }
                } onIgnore: {
                    viewModel.pendingLocalResend = false
                }
            }

            // Pending server update banner
            if let serverUpdate = viewModel.pendingServerUpdate {
                let terminalStatuses: Set<ProposeStatus> = [.honored, .parted, .dissolved]
                if terminalStatuses.contains(serverUpdate.status) {
                    PendingServerStatusBannerView(
                        status: serverUpdate.status,
                        isApplying: viewModel.isApplyingServerUpdate
                    ) {
                        Task {
                            await viewModel.acceptServerPropose(serverUpdate)
                            onSigned()
                        }
                    } onIgnore: {
                        viewModel.pendingServerUpdate = nil
                    }
                } else {
                    let isSelfSigned = viewModel.defaultIdentity?.publicKey == viewModel.propose.counterpartyPublicKey
                    PendingSignatureBannerView(
                        counterpartyNickname: viewModel.otherParticipantNames,
                        message: isSelfSigned ? "Your signature was sent to the server. Save locally?" : nil,
                        isAccepting: viewModel.isApplyingServerUpdate
                    ) {
                        Task {
                            await viewModel.acceptServerPropose(serverUpdate)
                            onSigned()
                        }
                    } onIgnore: {
                        viewModel.pendingServerUpdate = nil
                    }
                }
            }

            // Sign button (shown when identity is counterparty and status is proposed)
            if viewModel.shouldShowSignButton {
                signButton
            }

            // Dissolve button (only available in proposed state)
            if viewModel.shouldShowDissolveButton {
                dissolveButton
            }

            // Honor / Part buttons (when in signed state)
            if viewModel.shouldShowHonorPartButtons {
                honorPartButtons
            }

            if viewModel.shouldExplainNotParticipating {
                Text("The default key of this Space does not take part in this Propose. To sign, dissolve, honor or part, choose the key that does as the default in Edit Space.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.showProposeDetail = true
        }
        .task(id: propose.localStatus) {
            await viewModel.checkServerStatus()
        }
        .task(id: serverCheckTrigger) {
            await viewModel.checkServerStatus()
        }
        .task {
            await viewModel.loadDefaultIdentity()
        }
        .task {
            viewModel.loadContactNicknames()
        }
        .onChange(of: propose.updatedAt) { _, _ in
            viewModel.propose = propose
            viewModel.shareURL = nil
        }
        .onChange(of: space.updatedAt) { _, _ in
            Task { await viewModel.updateSpace(space) }
        }
        .sheet(isPresented: $viewModel.showProposeDetail) {
            ProposeDetailView(propose: viewModel.propose, space: viewModel.space)
        }
    }

    // MARK: - Sub Views

    @ViewBuilder
    private var statusBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: viewModel.displayStatus.statusIcon)
                .font(.caption2)
                .foregroundStyle(viewModel.displayStatus.statusColor)
            Text(viewModel.displayStatus.statusLabel)
                .font(.caption2)
                .foregroundStyle(viewModel.displayStatus.statusColor)

            Image(systemName: viewModel.serverStatus.icon)
                .font(.caption2)
                .foregroundStyle(viewModel.serverStatus.color)
            Text(viewModel.serverStatus.description)
                .font(.caption2)
                .foregroundStyle(viewModel.serverStatus.color)
        }
    }

    @ViewBuilder
    private var actionBar: some View {
        HStack {
            Button {
                Task { await viewModel.resendToServer() }
            } label: {
                if viewModel.resendState == .running {
                    ProgressView()
                        .scaleEffect(0.7)
                } else {
                    Label("Resend", systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                        .font(.caption)
                }
            }
            .buttonStyle(.borderless)
            .disabled(viewModel.resendState == .running || viewModel.serverStatus == .exists || viewModel.serverStatus == .localOnly)
            .opacity((viewModel.resendState == .running || viewModel.serverStatus == .exists || viewModel.serverStatus == .localOnly) ? 0.5 : 1.0)

            if let url = viewModel.shareURL {
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .labelStyle(.iconOnly)
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            } else {
                Button {
                    viewModel.prepareShare()
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .labelStyle(.iconOnly)
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder
    private var statusMessages: some View {
        OperationStatusRow(state: viewModel.resendState, successLabel: "Sent to server")
        OperationStatusRow(state: viewModel.signState, successLabel: "Signed")
        OperationStatusRow(state: viewModel.honorState, successLabel: "Honored")
        OperationStatusRow(state: viewModel.partState, successLabel: "Parted")
        OperationStatusRow(state: viewModel.dissolveState, successLabel: "Dissolved")
    }

    @ViewBuilder
    private var signButton: some View {
        HStack {
            Spacer()
            Button {
                guard let identity = viewModel.signingIdentity else { return }
                Task { await viewModel.signPropose(with: identity) }
            } label: {
                if viewModel.signState == .running {
                    HStack(spacing: 4) {
                        ProgressView()
                            .scaleEffect(0.6)
                        Text("Signing...")
                            .font(.caption)
                    }
                } else {
                    Label("Sign", systemImage: "signature")
                        .font(.caption)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.signState == .running)
        }
    }

    @ViewBuilder
    private var dissolveButton: some View {
        HStack {
            Spacer()
            Button {
                guard let identity = viewModel.participatingIdentity else { return }
                Task { await viewModel.dissolvePropose(with: identity) }
            } label: {
                if viewModel.dissolveState == .running {
                    ProgressView().scaleEffect(0.7)
                } else if viewModel.dissolveState == .succeeded {
                    Label("Dissolved", systemImage: "trash.circle.fill").font(.caption)
                } else {
                    Label("Dissolve", systemImage: "trash.circle").font(.caption)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.red)
            .disabled(viewModel.dissolveState == .running || viewModel.participatingIdentity == nil)
        }
    }

    @ViewBuilder
    private var honorPartButtons: some View {
        HStack(spacing: 8) {
            Spacer()

            Button {
                guard let identity = viewModel.participatingIdentity else { return }
                Task {
                    await viewModel.honorPropose(with: identity)
                    onSigned()
                }
            } label: {
                if viewModel.honorState == .running {
                    ProgressView().scaleEffect(0.7)
                } else if viewModel.myHonorSigned || viewModel.hasLocallyHonored {
                    Label("Honored", systemImage: "checkmark.seal.fill").font(.caption)
                } else {
                    Label("Honor", systemImage: "checkmark.seal").font(.caption)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(viewModel.myHonorSigned || viewModel.hasLocallyHonored ? .green : .primary)
            .disabled(
                viewModel.honorState == .running
                || viewModel.participatingIdentity == nil
                || viewModel.myHonorSigned
                || viewModel.myPartSigned
                || viewModel.hasLocallyHonored
                || viewModel.hasLocallyParted
            )

            Button {
                guard let identity = viewModel.participatingIdentity else { return }
                Task {
                    await viewModel.partPropose(with: identity)
                    onSigned()
                }
            } label: {
                if viewModel.partState == .running {
                    ProgressView().scaleEffect(0.7)
                } else if viewModel.myPartSigned || viewModel.hasLocallyParted {
                    Label("Parted", systemImage: "xmark.seal.fill").font(.caption)
                } else {
                    Label("Part", systemImage: "xmark.seal").font(.caption)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(viewModel.myPartSigned || viewModel.hasLocallyParted ? .orange : .primary)
            .disabled(
                viewModel.partState == .running
                || viewModel.participatingIdentity == nil
                || viewModel.myPartSigned
                || viewModel.hasLocallyParted
                || viewModel.hasLocallyHonored
            )
        }
    }
}

// MARK: - OperationStatusRow

private struct OperationStatusRow: View {
    let state: AsyncOperationState
    let successLabel: String

    var body: some View {
        switch state {
        case .succeeded:
            HStack {
                Image(systemName: "checkmark.circle.fill").font(.caption2).foregroundStyle(.green)
                Text(successLabel).font(.caption2).foregroundStyle(.green)
            }
        case .failed(let message):
            HStack {
                Image(systemName: "xmark.circle.fill").font(.caption2).foregroundStyle(.red)
                Text(message).font(.caption2).foregroundStyle(.red)
            }
        default:
            EmptyView()
        }
    }
}

// MARK: - ProposeStatus Extensions for UI

private extension ProposeStatus {
    var statusIcon: String {
        switch self {
        case .proposed:  return "clock"
        case .signed:    return "checkmark.circle"
        case .honored:   return "checkmark.seal.fill"
        case .parted:    return "xmark.seal"
        case .dissolved: return "trash.circle"
        }
    }

    var statusColor: Color {
        switch self {
        case .proposed:  return .orange
        case .signed:    return .blue
        case .honored:   return .green
        case .parted:    return .gray
        case .dissolved: return .red
        }
    }

    var statusLabel: String {
        switch self {
        case .proposed:  return "Proposed"
        case .signed:    return "Signed"
        case .honored:   return "Honored"
        case .parted:    return "Parted"
        case .dissolved: return "Dissolved"
        }
    }
}

#Preview("Propose Row") {
    let space = Space(
        id: UUID(),
        name: "Preview Space",
        url: "https://example.com",
        defaultIdentityID: nil,
        orderIndex: 0,
        createdAt: .now,
        updatedAt: .now
    )

    let propose = Propose(
        id: UUID(),
        spaceID: space.id,
        message: "Preview message",
        creatorPublicKey: "creatorPubKey",
        creatorSignature: "creatorSig",
        counterpartyPublicKey: "counterpartyPubKey",
        counterpartySignSignature: nil,
        createdAt: .now,
        updatedAt: .now
    )

    ProposeRowView(propose: propose, space: space, onSigned: {})
}
