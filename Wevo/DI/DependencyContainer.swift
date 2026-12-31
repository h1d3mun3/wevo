//
//  DependencyContainer.swift
//  Wevo
//
//  Created on 3/11/26.
//

import SwiftUI
import SwiftData

// MARK: - Protocol

@MainActor
protocol DependencyContainer {
    var keychainRepository: KeychainRepository { get }
    var spaceRepository: SpaceRepository { get }
    var proposeRepository: ProposeRepository { get }
    var contactRepository: ContactRepository { get }
    var authenticateAndExportIdentityUseCase: any AuthenticateAndExportIdentityUseCase { get }
    var exportIdentityAsContactUseCase: any ExportIdentityAsContactUseCase { get }
    var cleanupExportFileUseCase: any CleanupExportFileUseCase { get }
}

// MARK: - App Implementation

@MainActor
final class AppDependencyContainer: DependencyContainer {
    private let modelContext: ModelContext

    private(set) lazy var keychainRepository: KeychainRepository = KeychainRepositoryImpl()
    private(set) lazy var spaceRepository: SpaceRepository = SpaceRepositoryImpl(modelContext: modelContext)
    private(set) lazy var proposeRepository: ProposeRepository = RoutingProposeRepository(
        p256: ProposeRepositoryImpl(modelContext: modelContext),
        tagged: TaggedProposeRepository(modelContext: modelContext)
    )
    private(set) lazy var contactRepository: ContactRepository = RoutingContactRepository(
        p256: ContactRepositoryImpl(modelContext: modelContext),
        tagged: TaggedContactRepository(modelContext: modelContext)
    )
    private(set) lazy var authenticateAndExportIdentityUseCase: any AuthenticateAndExportIdentityUseCase = AuthenticateAndExportIdentityUseCaseImpl(keychainRepository: keychainRepository)
    private(set) lazy var exportIdentityAsContactUseCase: any ExportIdentityAsContactUseCase = ExportIdentityAsContactUseCaseImpl()
    private(set) lazy var cleanupExportFileUseCase: any CleanupExportFileUseCase = CleanupExportFileUseCaseImpl()

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }
}

// MARK: - SwiftUI Environment

private struct DependencyContainerKey: EnvironmentKey {
    @MainActor static let defaultValue: any DependencyContainer = PlaceholderDependencyContainer()
}

extension EnvironmentValues {
    var dependencies: any DependencyContainer {
        get { self[DependencyContainerKey.self] }
        set { self[DependencyContainerKey.self] = newValue }
    }
}

// MARK: - Placeholder (crashes if used without proper setup)

@MainActor
private final class PlaceholderDependencyContainer: DependencyContainer {
    var keychainRepository: KeychainRepository {
        fatalError("DependencyContainer not configured. Set .environment(\\.dependencies, ...) in WevoApp.")
    }
    var spaceRepository: SpaceRepository {
        fatalError("DependencyContainer not configured. Set .environment(\\.dependencies, ...) in WevoApp.")
    }
    var proposeRepository: ProposeRepository {
        fatalError("DependencyContainer not configured. Set .environment(\\.dependencies, ...) in WevoApp.")
    }
    var contactRepository: ContactRepository {
        fatalError("DependencyContainer not configured. Set .environment(\\.dependencies, ...) in WevoApp.")
    }
    var authenticateAndExportIdentityUseCase: any AuthenticateAndExportIdentityUseCase {
        fatalError("DependencyContainer not configured. Set .environment(\\.dependencies, ...) in WevoApp.")
    }
    var exportIdentityAsContactUseCase: any ExportIdentityAsContactUseCase {
        fatalError("DependencyContainer not configured. Set .environment(\\.dependencies, ...) in WevoApp.")
    }
    var cleanupExportFileUseCase: any CleanupExportFileUseCase {
        fatalError("DependencyContainer not configured. Set .environment(\\.dependencies, ...) in WevoApp.")
    }
}
