#if os(iOS)
import AppIntents
import Foundation
import SwiftData
import UIKit

enum AppCaptureIntentError: Error, CustomLocalizedStringResourceConvertible {
    case emptyAppName
    case unavailableStore

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .emptyAppName:
            "Enter an app name."
        case .unavailableStore:
            "DayTimeline's local capture store is unavailable."
        }
    }
}

struct RecordAppOpenedIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "App Opened"
    static var description = IntentDescription(
        "Records when a tracked app opens. Pair this with a Shortcuts personal automation."
    )
    static var openAppWhenRun = false

    @Parameter(title: "App Name")
    var appName: String

    init() {}

    init(appName: String) {
        self.appName = appName
    }

    func perform() async throws -> some IntentResult {
        try await AppCaptureIntentCommandCenter.record(
            kind: .opened,
            appName: appName
        )
        return .result()
    }
}

struct RecordAppClosedIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "App Closed"
    static var description = IntentDescription(
        "Records when a tracked app closes. Pair this with a Shortcuts personal automation."
    )
    static var openAppWhenRun = false

    @Parameter(title: "App Name")
    var appName: String

    init() {}

    init(appName: String) {
        self.appName = appName
    }

    func perform() async throws -> some IntentResult {
        try await AppCaptureIntentCommandCenter.record(
            kind: .closed,
            appName: appName
        )
        return .result()
    }
}

struct DayTimelineAppCaptureShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordAppOpenedIntent(),
            phrases: [
                "Record an app opening in \(.applicationName)",
                "Start app capture in \(.applicationName)",
            ],
            shortTitle: "App Opened",
            systemImageName: "arrow.up.forward.app"
        )
        AppShortcut(
            intent: RecordAppClosedIntent(),
            phrases: [
                "Record an app closing in \(.applicationName)",
                "Stop app capture in \(.applicationName)",
            ],
            shortTitle: "App Closed",
            systemImageName: "arrow.down.right.app"
        )
    }
}

@MainActor
enum AppCaptureIntentCommandCenter {
    static var modelContainer: ModelContainer?

    static func record(
        kind: AppCaptureEventKind,
        appName: String,
        at date: Date = .now
    ) async throws {
        let normalizedName = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty else {
            throw AppCaptureIntentError.emptyAppName
        }
        guard let context = modelContainer?.mainContext else {
            throw AppCaptureIntentError.unavailableStore
        }

        let templates = try context.fetch(
            FetchDescriptor<PersistedAppCaptureTemplate>()
        )
        let iPhoneCategoryID = try context.fetch(
            FetchDescriptor<PersistedLifeCategory>()
        ).first(where: {
            $0.name.compare(
                AppCaptureDefaults.categoryName,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) == .orderedSame
        })?.id
        let template: PersistedAppCaptureTemplate
        if let existing = templates.first(where: {
            $0.name.compare(normalizedName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) {
            template = existing
            if template.categoryId == nil {
                template.categoryId = iPhoneCategoryID
                template.updatedAt = date
            }
        } else {
            template = PersistedAppCaptureTemplate(
                name: normalizedName,
                categoryId: iPhoneCategoryID
            )
            context.insert(template)
        }

        try AppCaptureReconciler.recordEvent(
            template: template,
            kind: kind,
            at: date,
            source: .shortcutsAutomation,
            in: context
        )

        switch kind {
        case .opened:
            let categories = try context.fetch(
                FetchDescriptor<PersistedLifeCategory>()
            )
            let pendingSessions = try context.fetch(
                FetchDescriptor<PersistedPendingAppSession>()
            )
            let activityStartDate = pendingSessions
                .filter {
                    $0.templateId == template.id
                        && $0.state == .open
                        && $0.endAt == nil
                }
                .max(by: { $0.startAt < $1.startAt })?
                .startAt ?? date
            let category = template.categoryId.flatMap { categoryID in
                categories.first { $0.id == categoryID }
            }
            await AppCaptureLiveActivityManager.start(
                templateID: template.id,
                title: template.name,
                categoryName: category?.name ?? AppCaptureDefaults.categoryName,
                symbolName: category?.symbolName ?? AppCaptureDefaults.categorySymbolName,
                accentColorName: category?.colorName ?? AppCaptureDefaults.categoryColorName,
                at: activityStartDate
            )
        case .closed:
            await AppCaptureLiveActivityManager.end(templateID: template.id)
        }
    }

    static func finish(templateID: String) async throws {
        guard let id = UUID(uuidString: templateID),
              let context = modelContainer?.mainContext
        else {
            return
        }

        let templates = try context.fetch(
            FetchDescriptor<PersistedAppCaptureTemplate>()
        )
        guard let template = templates.first(where: { $0.id == id }) else {
            await AppCaptureLiveActivityManager.end(templateID: id)
            return
        }

        try await record(
            kind: .closed,
            appName: template.name,
            at: .now
        )
    }
}

struct AppCaptureLiveActivityCleanupGate {
    private var activeGeneration: UUID?

    mutating func begin() -> UUID {
        let generation = UUID()
        activeGeneration = generation
        return generation
    }

    mutating func finish(_ generation: UUID) -> Bool {
        guard activeGeneration == generation else {
            return false
        }
        activeGeneration = nil
        return true
    }
}

@MainActor
final class AppCaptureDeviceLockMonitor: NSObject {
    static let shared = AppCaptureDeviceLockMonitor()

    private var modelContainer: ModelContainer?
    private var isInstalled = false
    private var cleanupGate = AppCaptureLiveActivityCleanupGate()
    private var cleanupBackgroundTask: UIBackgroundTaskIdentifier = .invalid

    func install(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        guard !isInstalled else {
            return
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(protectedDataWillBecomeUnavailable),
            name: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(protectedDataDidBecomeAvailable),
            name: UIApplication.protectedDataDidBecomeAvailableNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(protectedDataDidBecomeAvailable),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        isInstalled = true
    }

    @objc
    private func protectedDataWillBecomeUnavailable() {
        guard let context = modelContainer?.mainContext else {
            return
        }

        do {
            let closedCount = try AppCaptureReconciler.closeOpenSessionsForDeviceLock(
                in: context,
                at: .now
            )
            guard closedCount > 0 else {
                return
            }

            endLiveActivitiesWithBackgroundTime()
        } catch {
            assertionFailure("Unable to close App Capture sessions at device lock: \(error)")
        }
    }

    @objc
    private func protectedDataDidBecomeAvailable() {
        let start = StartupPerformance.begin("AppCapture.unlockReconcile")
        defer { StartupPerformance.end("AppCapture.unlockReconcile", since: start) }
        guard let context = modelContainer?.mainContext else {
            return
        }

        do {
            guard try AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(
                in: context
            ) else {
                return
            }
            endLiveActivitiesWithBackgroundTime()
        } catch {
            assertionFailure("Unable to reconcile App Capture activities after device unlock: \(error)")
        }
    }

    private func endLiveActivitiesWithBackgroundTime() {
        let application = UIApplication.shared
        if cleanupBackgroundTask != .invalid {
            application.endBackgroundTask(cleanupBackgroundTask)
            cleanupBackgroundTask = .invalid
        }

        let generation = cleanupGate.begin()
        cleanupBackgroundTask = application.beginBackgroundTask(
            withName: "Finish App Capture Live Activities"
        ) { [weak self] in
            Task { @MainActor in
                self?.finishLiveActivityCleanup(generation: generation)
            }
        }

        Task { @MainActor [weak self] in
            await AppCaptureLiveActivityManager.endAll()
            self?.finishLiveActivityCleanup(generation: generation)
        }
    }

    private func finishLiveActivityCleanup(generation: UUID) {
        guard cleanupGate.finish(generation) else {
            return
        }

        let backgroundTask = cleanupBackgroundTask
        cleanupBackgroundTask = .invalid
        guard backgroundTask != .invalid else {
            return
        }
        UIApplication.shared.endBackgroundTask(backgroundTask)
    }
}
#endif
