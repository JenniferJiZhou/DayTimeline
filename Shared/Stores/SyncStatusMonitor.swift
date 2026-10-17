import CloudKit
import CoreData
import Foundation
import Observation

/// Watches iCloud sync for the synced store and keeps a small, human-readable
/// status: the last successful upload and download, the current problem (for
/// example a full iCloud account), and whether an iCloud account is available.
/// Sync used to fail silently; this is what the Settings "iCloud Sync" row shows.
@MainActor
@Observable
final class SyncStatusMonitor {
    private(set) var state: SyncStatusState

    @ObservationIgnored private let containerIdentifier: String?
    @ObservationIgnored private let defaults: UserDefaults
    /// Which kind of event raised the current problem, so only a later success of
    /// the same kind clears it (a full account blocks uploads but not downloads).
    @ObservationIgnored private var problemEventType: NSPersistentCloudKitContainer.EventType?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private static let lastImportKey = "dayTimeline.sync.lastSuccessfulImport"
    private static let lastExportKey = "dayTimeline.sync.lastSuccessfulExport"

    var summary: SyncStatusPresentation.Summary {
        SyncStatusPresentation.summary(for: state)
    }

    init(containerIdentifier: String?, isCloudSyncEnabled: Bool, defaults: UserDefaults = .standard) {
        self.containerIdentifier = containerIdentifier
        self.defaults = defaults
        state = SyncStatusState(
            isCloudSyncEnabled: isCloudSyncEnabled,
            lastSuccessfulImport: defaults.object(forKey: Self.lastImportKey) as? Date,
            lastSuccessfulExport: defaults.object(forKey: Self.lastExportKey) as? Date,
            isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
        guard isCloudSyncEnabled else { return }

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.state.isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        })
        observers.append(center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event
            else { return }
            MainActor.assumeIsolated { self?.record(event) }
        })
        observers.append(center.addObserver(
            forName: .CKAccountChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAccountStatus() }
        })
        refreshAccountStatus()
    }

    private func record(_ event: NSPersistentCloudKitContainer.Event) {
        guard let endDate = event.endDate else { return } // still running

        if event.succeeded {
            switch event.type {
            case .import:
                state.lastSuccessfulImport = endDate
                defaults.set(endDate, forKey: Self.lastImportKey)
            case .export:
                state.lastSuccessfulExport = endDate
                defaults.set(endDate, forKey: Self.lastExportKey)
            default:
                break
            }
            if problemEventType == nil || problemEventType == event.type {
                state.problem = nil
                state.problemSince = nil
                problemEventType = nil
            }
            return
        }

        guard let error = event.error else { return }
        let problem = Self.problem(from: error)
        if state.problem != problem {
            state.problemSince = endDate
        }
        state.problem = problem
        problemEventType = event.type
    }

    private func refreshAccountStatus() {
        guard let containerIdentifier else { return }
        CKContainer(identifier: containerIdentifier).accountStatus { [weak self] status, _ in
            let account: SyncAccountState
            switch status {
            case .available: account = .available
            case .noAccount: account = .noAccount
            case .restricted: account = .restricted
            case .temporarilyUnavailable: account = .temporarilyUnavailable
            case .couldNotDetermine: account = .unknown
            @unknown default: account = .unknown
            }
            Task { @MainActor in
                self?.state.account = account
            }
        }
    }

    /// Unwraps the CloudKit error Core Data reports for a failed sync event,
    /// including the per-record errors of a partial failure.
    nonisolated static func problem(from error: Error) -> SyncProblem {
        let nsError = error as NSError
        let cloudKitError = nsError.domain == CKErrorDomain
            ? nsError
            : (nsError.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap { $0.domain == CKErrorDomain ? $0 : nil }
        guard let cloudKitError else {
            return .other(nsError.localizedDescription)
        }
        let partial = cloudKitError.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Error] ?? [:]
        let underlying = partial.values.map { ($0 as NSError).code }
        return SyncProblem.fromCloudKitCode(
            cloudKitError.code,
            underlying: underlying,
            message: cloudKitError.localizedDescription
        )
    }
}
