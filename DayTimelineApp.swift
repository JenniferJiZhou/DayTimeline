import SwiftData
import SwiftUI
import os
#if os(macOS)
import AppKit
#endif
#if os(iOS)
import UIKit
import UserNotifications
#endif

#if os(iOS)
final class DayTimelineAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        LocalNotificationService.registerPlannedEventReviewCategory()
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        _ = LocalNotificationService.handlePlannedEventReviewResponse(response)
        completionHandler()
    }
}
#endif

@main
struct DayTimelineApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let modelContainer: ModelContainer
    private let persistenceFailure: String?
    @State private var calendarStore: CalendarStore
    @State private var matrixStore: MatrixStore
    @State private var syncStatusMonitor: SyncStatusMonitor
    @State private var sharedFocusSyncMonitor: SharedFocusSyncMonitor
    @AppStorage("dayTimeline.appearance")
    private var appearanceRawValue = AppAppearance.system.rawValue
    #if os(iOS)
    @UIApplicationDelegateAdaptor(DayTimelineAppDelegate.self) private var appDelegate
    #endif

    init() {
        let container: ModelContainer
        do {
            container = try StartupPerformance.measure("Persistence.open") {
                try DayTimelinePersistence.makeContainer()
            }
            persistenceFailure = nil
        } catch {
            // The on-disk stores could not be opened. Start on an empty in-memory
            // store so the app still launches and can tell the user, instead of
            // crashing on every launch. Nothing written this session is kept.
            DayTimelinePersistence.logger.fault("Unable to open stores: \(String(describing: error), privacy: .public)")
            container = DayTimelinePersistence.makeInMemoryFallbackContainer()
            persistenceFailure = String(describing: error)
        }

        modelContainer = container
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["DAYTIMELINE_TIMER_COMPLETION_STRESS"] == "1" {
            Self.prepareTimerCompletionStressScenario(in: container.mainContext)
        }
        #endif
        #if os(iOS)
        TimerLiveActivityCommandCenter.modelContainer = container
        AppCaptureIntentCommandCenter.modelContainer = container
        AppCaptureDeviceLockMonitor.shared.install(modelContainer: container)
        #endif
        #if os(macOS)
        if persistenceFailure == nil {
            MacLaunchAtLogin.registerIfPossible()
            MacCommandInboxMonitor.start(modelContainer: container)
        }
        #endif
        // Built after the macOS command inbox has processed pending commands,
        // the same order the lazy @StateObject construction used to give.
        // Created before the stores' first saves so it sees the launch's first sync events.
        _syncStatusMonitor = State(initialValue: SyncStatusMonitor(
            containerIdentifier: DayTimelinePersistence.syncContainerIdentifier,
            isCloudSyncEnabled: persistenceFailure == nil && DayTimelinePersistence.isCloudSyncEnabled
        ))
        let initialCalendarStore = StartupPerformance.measure("CalendarStore.init") {
            CalendarStore(modelContext: container.mainContext)
        }
        let initialMatrixStore = StartupPerformance.measure("MatrixStore.init") {
            MatrixStore(modelContext: container.mainContext)
        }
        _calendarStore = State(initialValue: initialCalendarStore)
        _matrixStore = State(initialValue: initialMatrixStore)
        _sharedFocusSyncMonitor = State(initialValue: StartupPerformance.measure("SharedFocusMonitor.init") {
            SharedFocusSyncMonitor(container: container)
        })
        #if os(macOS)
        MacCommandInboxMonitor.onCommandsProcessed = {
            initialCalendarStore.refreshFromPersistentStore()
            initialMatrixStore.refresh()
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView(store: calendarStore, matrixStore: matrixStore)
                .overlay(alignment: .top) {
                    if let persistenceFailure {
                        PersistenceFailureBanner(
                            storeDirectory: DayTimelinePersistence.storeDirectoryPath,
                            detail: persistenceFailure
                        )
                    }
                }
                .environment(\.font, AppTypography.text(.body))
                .environment(syncStatusMonitor)
                .preferredColorScheme(selectedAppearance.preferredColorScheme)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        StartupPerformance.measure("Foreground.sharedFocus") {
                            sharedFocusSyncMonitor.refresh()
                        }
                    }
                    #if os(iOS)
                    if phase == .active {
                        StartupPerformance.measure("Foreground.continuousUse") {
                            _ = ScreenTimeContinuousUseCoordinator.reconcile()
                        }
                    }
                    #endif
                }
        }
        .modelContainer(modelContainer)

        #if os(macOS)
        MenuBarExtra {
            MenuBarRunningTimerMenu()
                .modelContainer(modelContainer)
        } label: {
            MenuBarRunningTimerLabel()
                .modelContainer(modelContainer)
        }
        #endif
    }

    private var selectedAppearance: AppAppearance {
        AppAppearance(rawValue: appearanceRawValue) ?? .system
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Opt-in, simulator-only fixture. The associated launch flag also disables
    /// CloudKit so synthetic history stays inside the simulator.
    @MainActor
    private static func prepareTimerCompletionStressScenario(in context: ModelContext) {
        do {
            let fixtureCategoryID = UUID(uuidString: "78C82AF1-52A8-4002-B2D4-E2345989ABCF")!
            let fixtureID = fixtureCategoryID
            let categories = try context.fetch(FetchDescriptor<PersistedLifeCategory>(
                predicate: #Predicate { $0.id == fixtureID }
            ))
            if categories.isEmpty {
                context.insert(PersistedLifeCategory(
                    id: fixtureCategoryID, name: "Simulator Stress", symbolName: "timer",
                    colorName: "blue", sortOrder: 999
                ))
                for index in 0..<10_000 {
                    let start = Date.now.addingTimeInterval(-Double(index + 1) * 7_200)
                    context.insert(PersistedActualSession(
                        title: "Synthetic session \(index)", categoryId: fixtureCategoryID,
                        startTime: start, endTime: start.addingTimeInterval(1_800)
                    ))
                }
                for index in 0..<1_000 {
                    context.insert(PersistedPersonalTaskItem(
                        kindRawValue: "task", title: "Synthetic task \(index)",
                        isCompleted: index.isMultiple(of: 2), sortOrder: Double(index)
                    ))
                }
                try context.save()
            }
            // A separate opt-in adds capture history plus a ready inbox, to
            // exercise a restored timer card while accumulated records exist.
            // The enclosing stress flag already disables simulator CloudKit.
            if ProcessInfo.processInfo.environment["DAYTIMELINE_CAPTURE_BACKLOG_STRESS"] == "1" {
                let existing = try context.fetchCount(FetchDescriptor<PersistedPendingAppSession>(
                    predicate: #Predicate { $0.templateId == fixtureID }
                ))
                if existing == 0 {
                    let now = Date.now
                    for index in 0..<10_000 {
                        let start = now.addingTimeInterval(-Double(index + 1) * 120)
                        context.insert(PersistedPendingAppSession(
                            templateId: fixtureID, titleSnapshot: "Synthetic captured app",
                            symbolNameSnapshot: "app.fill", colorNameSnapshot: "blue",
                            categoryIdSnapshot: fixtureID, startAt: start,
                            endAt: start.addingTimeInterval(60),
                            state: index < 1_000 ? .ready : .confirmed,
                            createdAt: start, updatedAt: start
                        ))
                    }
                    try context.save()
                }
                DayTimelinePersistence.logger.info("Capture backlog fixture ready: 1000 ready, 9000 confirmed")
            }
            // Recreate only the fixture timer, so repeated launches can test
            // restoring a completed session without duplicating the history.
            let timerID = "simulator-timer-completion-stress"
            let timers = try context.fetch(FetchDescriptor<PersistedActiveTimer>())
            guard timers.isEmpty else { return }
            let start = Date.now.addingTimeInterval(-1_800)
            let timer = PersistedActiveTimer(
                idValue: timerID, modeRawValue: FocusTimerMode.stopwatch.rawValue,
                activeTimerMode: .focus, title: "Simulator discard stress",
                categoryName: "Simulator Stress", categorySymbolName: "timer",
                categoryColorName: "blue", startedAt: start,
                currentActiveSegmentStartedAt: start,
                stateRawValue: FocusTimerState.running.rawValue
            )
            timer.complete(at: .now)
            context.insert(timer)
            try context.save()
            DayTimelinePersistence.logger.info("Timer completion stress fixture ready: 10000 sessions, 1000 tasks")
        } catch {
            DayTimelinePersistence.logger.error("Timer completion stress fixture failed: \(String(describing: error), privacy: .public)")
        }
    }
    #endif
}

private struct PersistenceFailureBanner: View {
    var storeDirectory: String
    var detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Your data could not be opened", systemImage: "exclamationmark.triangle.fill")
                .font(AppTypography.text(.headline, weight: .semibold))
            Text("DayTimeline started with an empty temporary store. Nothing you add now will be saved. Your data files are still on disk in:")
                .font(AppTypography.text(.caption))
            Text(storeDirectory)
                .font(.caption.monospaced())
                .textSelection(.enabled)
            Text(detail)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .padding(12)
        .frame(maxWidth: 560, alignment: .leading)
        .background(.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(12)
    }
}

@MainActor
private enum DayTimelinePersistence {
    private static let migrationCompletedKey = "dayTimeline.persistence.storeSplit.v1.completed"
    private static let localStoreFileName = "DayTimelineLocal.store"
    // A CloudKit container generation must never reuse a store carrying another
    // container's mirroring metadata. Core Data treats that as an account change
    // and can purge mirrored rows while resetting the store.
    private static let synchronizedStoreFileName = "DayTimelineCloudSync-v1.store"
    private static let backupDirectoryName = "DayTimelinePreStoreSplitBackup-v1"
    private static let timerSnapshotFileName = "DayTimelineActiveTimerMigration-v1.json"
    private static let cloudPreparationBackupCompletedKey =
        "dayTimeline.persistence.preCloudBackup.v3.completed"
    private static let cloudPreparationBackupDirectoryName =
        "DayTimelinePreCloudBackup-v3"
    private static let detachedStoreRecoveryCompletedKey =
        "dayTimeline.persistence.detachedStoreRecovery.v1.completed"
    private static let detachedStoreRecoveryDirectoryName =
        "DayTimelineDetachedStoreRecovery-v1"
    private static let cloudKitContainerIdentifier =
        "iCloud.com.JenniferJi.DayTimeline.Sync"

    static let logger = Logger(subsystem: "com.JenniferJi.DayTimeline", category: "Persistence")

    static var syncContainerIdentifier: String { cloudKitContainerIdentifier }

    /// Whether the synced store mirrors to CloudKit in this launch.
    static var isCloudSyncEnabled: Bool {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        #if targetEnvironment(simulator)
        if environment["DAYTIMELINE_TIMER_COMPLETION_STRESS"] == "1" { return false }
        #endif
        return environment["DAYTIMELINE_RUN_STORE_SPLIT_SELF_TEST"] != "1"
            && environment["DAYTIMELINE_DISABLE_CLOUD_SYNC"] != "1"
        #else
        return true
        #endif
    }

    static var storeDirectoryPath: String {
        ModelConfiguration(schema: legacySchema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
            .url
            .deletingLastPathComponent()
            .path
    }

    static func makeInMemoryFallbackContainer() -> ModelContainer {
        do {
            return try ModelContainer(
                for: combinedSchema,
                configurations: [ModelConfiguration(schema: combinedSchema, isStoredInMemoryOnly: true)]
            )
        } catch {
            // An in-memory store with the app's own schema cannot fail short of a
            // programming error, so there is nothing left to fall back to.
            fatalError("Unable to create in-memory fallback container: \(error)")
        }
    }

    /// Runs a one-time preparation step without letting its failure block launch.
    /// The step's completion flag is only set inside `body` on success, so a
    /// failed step is retried on the next launch.
    @discardableResult
    private static func attempt<T>(_ step: String, _ body: () throws -> T) -> T? {
        do {
            return try body()
        } catch {
            logger.error("\(step, privacy: .public) failed, skipping for this launch: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    static func makeContainer() throws -> ModelContainer {
        #if DEBUG
        if ProcessInfo.processInfo.environment["DAYTIMELINE_RUN_STORE_SPLIT_SELF_TEST"] == "1" {
            try runStoreSplitSelfTest()
        }
        #endif

        let legacyConfiguration = ModelConfiguration(
            schema: legacySchema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        let legacyStoreURL = legacyConfiguration.url
        let synchronizedStoreURL = synchronizedStoreURL(for: legacyStoreURL)
        let localStoreURL = localStoreURL(for: legacyStoreURL)
        let migrationWasCompleted = UserDefaults.standard.bool(forKey: migrationCompletedKey)

        attempt("Pre-cloud backup") {
            try backupStoresBeforeCloudPreparationIfNeeded(
                legacyStoreURL: legacyStoreURL,
                synchronizedStoreURL: synchronizedStoreURL,
                localStoreURL: localStoreURL
            )
        }

        // The store-split migration only completes when the legacy backup, the
        // timer snapshot, and the restore all succeed. Otherwise it is retried.
        var timerSnapshots: [ActiveTimerMigrationSnapshot]?
        if !migrationWasCompleted {
            timerSnapshots = attempt("Store-split migration snapshot") {
                try backupLegacyStoreIfPresent(at: legacyStoreURL)
                return try loadOrCreateTimerSnapshots(legacyStoreURL: legacyStoreURL)
            }
        }

        #if os(macOS)
        let detachedRecoveryBackedUp = attempt("Detached-store recovery backup") {
            try backupActiveStoreBeforeDetachedRecoveryIfNeeded(
                activeSynchronizedStoreURL: synchronizedStoreURL
            )
        } != nil
        #endif

        // Opening the stores is the one step that must succeed.
        let container = try makeSplitContainer(
            synchronizedStoreURL: synchronizedStoreURL,
            localStoreURL: localStoreURL
        )

        if let timerSnapshots {
            attempt("Store-split migration restore") {
                try restoreTimerSnapshots(timerSnapshots, into: container.mainContext)
                UserDefaults.standard.set(true, forKey: migrationCompletedKey)
            }
        }

        #if os(macOS)
        // Never merge the detached store without a fresh backup of the active one.
        if detachedRecoveryBackedUp {
            attempt("Detached-store recovery") {
                try recoverDetachedMacStoreIfNeeded(
                    into: container,
                    activeSynchronizedStoreURL: synchronizedStoreURL
                )
            }
        }
        #endif

        return container
    }

    private static var synchronizedSchema: Schema {
        Schema([
            PersistedLifeCategory.self,
            PersistedScheduledEvent.self,
            PersistedActualSession.self,
            PersistedDeadlineCategory.self,
            PersistedDeadlineItem.self,
            PersistedFocusItem.self,
            PersistedPersonalTaskItem.self,
            PersistedPersonalTaskProgressEntry.self,
            PersistedTinyTaskItem.self,
            PersistedSharedFocusSession.self,
            PersistedMatrix.self,
            PersistedMatrixPeriod.self,
            PersistedMatrixRow.self,
            PersistedMatrixItem.self,
            PersistedMatrixTransition.self,
            PersistedHabit.self,
            PersistedHabitEntry.self,
        ])
    }

    private static var localSchema: Schema {
        Schema([
            PersistedActiveTimer.self,
            PersistedAppCaptureTemplate.self,
            PersistedAppCaptureEvent.self,
            PersistedPendingAppSession.self,
        ])
    }

    private static var legacySchema: Schema {
        Schema([
            PersistedLifeCategory.self,
            PersistedScheduledEvent.self,
            PersistedActualSession.self,
            PersistedDeadlineCategory.self,
            PersistedDeadlineItem.self,
            PersistedActiveTimer.self,
            PersistedFocusItem.self,
            PersistedPersonalTaskItem.self,
            PersistedPersonalTaskProgressEntry.self,
            PersistedTinyTaskItem.self,
            PersistedAppCaptureTemplate.self,
            PersistedAppCaptureEvent.self,
            PersistedPendingAppSession.self,
        ])
    }

    private static var combinedSchema: Schema {
        Schema(versionedSchema: DayTimelineSchemaV1.self)
    }

    private static func makeSplitContainer(
        synchronizedStoreURL: URL,
        localStoreURL: URL
    ) throws -> ModelContainer {
        let synchronizedCloudDatabase: ModelConfiguration.CloudKitDatabase = isCloudSyncEnabled
            ? .private(cloudKitContainerIdentifier)
            : .none

        let synchronizedConfiguration = ModelConfiguration(
            "DayTimelineSynced",
            schema: synchronizedSchema,
            url: synchronizedStoreURL,
            cloudKitDatabase: synchronizedCloudDatabase
        )
        let localConfiguration = ModelConfiguration(
            "DayTimelineLocal",
            schema: localSchema,
            url: localStoreURL,
            cloudKitDatabase: .none
        )

        return try ModelContainer(
            for: combinedSchema,
            migrationPlan: DayTimelineMigrationPlan.self,
            configurations: [synchronizedConfiguration, localConfiguration]
        )
    }

    private static func localStoreURL(for synchronizedStoreURL: URL) -> URL {
        synchronizedStoreURL
            .deletingLastPathComponent()
            .appendingPathComponent(localStoreFileName)
    }

    private static func synchronizedStoreURL(for legacyStoreURL: URL) -> URL {
        legacyStoreURL
            .deletingLastPathComponent()
            .appendingPathComponent(synchronizedStoreFileName)
    }

    private static func backupStoresBeforeCloudPreparationIfNeeded(
        legacyStoreURL: URL,
        synchronizedStoreURL: URL,
        localStoreURL: URL
    ) throws {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: cloudPreparationBackupCompletedKey) else {
            return
        }

        let backupDirectory = synchronizedStoreURL
            .deletingLastPathComponent()
            .appendingPathComponent(
                cloudPreparationBackupDirectoryName,
                isDirectory: true
            )
        try backupStoreFiles(
            storeURLs: [legacyStoreURL, synchronizedStoreURL, localStoreURL],
            to: backupDirectory
        )
        defaults.set(true, forKey: cloudPreparationBackupCompletedKey)
    }

    private static func backupStoreFiles(
        storeURLs: [URL],
        to backupDirectory: URL
    ) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: backupDirectory,
            withIntermediateDirectories: true
        )

        for storeURL in storeURLs {
            let sourceURLs = [
                storeURL,
                URL(fileURLWithPath: storeURL.path + "-wal"),
                URL(fileURLWithPath: storeURL.path + "-shm"),
            ]

            for sourceURL in sourceURLs
            where fileManager.fileExists(atPath: sourceURL.path) {
                let destinationURL = backupDirectory.appendingPathComponent(
                    sourceURL.lastPathComponent
                )
                if !fileManager.fileExists(atPath: destinationURL.path) {
                    try fileManager.copyItem(at: sourceURL, to: destinationURL)
                }
            }
        }
    }

    private static func backupLegacyStoreIfPresent(at storeURL: URL) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: storeURL.path) else {
            return
        }

        let backupDirectory = storeURL
            .deletingLastPathComponent()
            .appendingPathComponent(backupDirectoryName, isDirectory: true)
        try fileManager.createDirectory(
            at: backupDirectory,
            withIntermediateDirectories: true
        )

        let sourceURLs = [
            storeURL,
            URL(fileURLWithPath: storeURL.path + "-wal"),
            URL(fileURLWithPath: storeURL.path + "-shm"),
        ]

        for sourceURL in sourceURLs where fileManager.fileExists(atPath: sourceURL.path) {
            let destinationURL = backupDirectory.appendingPathComponent(
                sourceURL.lastPathComponent
            )
            if !fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
            }
        }
    }

    private static func loadOrCreateTimerSnapshots(
        legacyStoreURL: URL
    ) throws -> [ActiveTimerMigrationSnapshot] {
        let snapshotURL = legacyStoreURL
            .deletingLastPathComponent()
            .appendingPathComponent(timerSnapshotFileName)

        if FileManager.default.fileExists(atPath: snapshotURL.path) {
            let data = try Data(contentsOf: snapshotURL)
            return try JSONDecoder().decode([ActiveTimerMigrationSnapshot].self, from: data)
        }

        guard FileManager.default.fileExists(atPath: legacyStoreURL.path) else {
            return []
        }

        let snapshots = try autoreleasepool { () throws -> [ActiveTimerMigrationSnapshot] in
            let legacyConfiguration = ModelConfiguration(
                schema: legacySchema,
                url: legacyStoreURL,
                cloudKitDatabase: .none
            )
            let legacyContainer = try ModelContainer(
                for: legacySchema,
                configurations: [legacyConfiguration]
            )
            let timers = try legacyContainer.mainContext.fetch(
                FetchDescriptor<PersistedActiveTimer>()
            )
            return timers.map(ActiveTimerMigrationSnapshot.init(timer:))
        }
        let encoded = try JSONEncoder().encode(snapshots)
        try encoded.write(to: snapshotURL, options: .atomic)
        return snapshots
    }

    private static func restoreTimerSnapshots(
        _ snapshots: [ActiveTimerMigrationSnapshot],
        into context: ModelContext
    ) throws {
        let existingTimers = try context.fetch(FetchDescriptor<PersistedActiveTimer>())
        let existingIDs = Set(existingTimers.map(\.idValue))

        for snapshot in snapshots where !existingIDs.contains(snapshot.idValue) {
            context.insert(snapshot.makeTimer())
        }

        try context.save()
    }

    #if os(macOS)
    private static func detachedMacStoreURL(
        activeSynchronizedStoreURL: URL
    ) -> URL? {
        let candidate = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent(synchronizedStoreFileName)
        guard candidate.standardizedFileURL
                != activeSynchronizedStoreURL.standardizedFileURL,
              FileManager.default.fileExists(atPath: candidate.path)
        else {
            return nil
        }
        return candidate
    }

    private static func backupActiveStoreBeforeDetachedRecoveryIfNeeded(
        activeSynchronizedStoreURL: URL
    ) throws {
        guard !UserDefaults.standard.bool(forKey: detachedStoreRecoveryCompletedKey),
              detachedMacStoreURL(
                activeSynchronizedStoreURL: activeSynchronizedStoreURL
              ) != nil
        else {
            return
        }
        let activeBackupDirectory = activeSynchronizedStoreURL
            .deletingLastPathComponent()
            .appendingPathComponent(detachedStoreRecoveryDirectoryName, isDirectory: true)
            .appendingPathComponent("ActiveBeforeMerge", isDirectory: true)
        try backupStoreFiles(
            storeURLs: [activeSynchronizedStoreURL],
            to: activeBackupDirectory
        )
    }

    private static func recoverDetachedMacStoreIfNeeded(
        into activeContainer: ModelContainer,
        activeSynchronizedStoreURL: URL
    ) throws {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: detachedStoreRecoveryCompletedKey) else {
            return
        }

        guard let detachedStoreURL = detachedMacStoreURL(
            activeSynchronizedStoreURL: activeSynchronizedStoreURL
        ) else {
            return
        }

        let recoveryDirectory = activeSynchronizedStoreURL
            .deletingLastPathComponent()
            .appendingPathComponent(detachedStoreRecoveryDirectoryName, isDirectory: true)
        let sourceSnapshotDirectory = recoveryDirectory.appendingPathComponent(
            "SourceSnapshot-\(UUID().uuidString)",
            isDirectory: true
        )
        let report = try mergeMissingSyncedRecords(
            from: detachedStoreURL,
            into: activeContainer,
            snapshotDirectory: sourceSnapshotDirectory
        )
        defaults.set(true, forKey: detachedStoreRecoveryCompletedKey)
        print("Recovered \(report.totalInserted) missing records from detached DayTimeline store")
    }
    #endif

    private static func mergeMissingSyncedRecords(
        from sourceStoreURL: URL,
        into activeContainer: ModelContainer,
        snapshotDirectory: URL
    ) throws -> SyncedStoreMergeReport {
        try backupStoreFiles(
            storeURLs: [sourceStoreURL],
            to: snapshotDirectory
        )
        let snapshotStoreURL = snapshotDirectory.appendingPathComponent(
            sourceStoreURL.lastPathComponent
        )
        let sourceConfiguration = ModelConfiguration(
            "DetachedRecoverySource",
            schema: synchronizedSchema,
            url: snapshotStoreURL,
            cloudKitDatabase: .none
        )
        let sourceContainer = try ModelContainer(
            for: synchronizedSchema,
            configurations: [sourceConfiguration]
        )
        let source = sourceContainer.mainContext
        let destination = ModelContext(activeContainer)
        destination.autosaveEnabled = false
        var report = SyncedStoreMergeReport()

        let existingLifeCategoryIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedLifeCategory>()).map(\.id)
        )
        let sourceLifeCategories = try source.fetch(
            FetchDescriptor<PersistedLifeCategory>()
        )
        for value in sourceLifeCategories where !existingLifeCategoryIDs.contains(value.id) {
            destination.insert(PersistedLifeCategory(
                id: value.id,
                name: value.name,
                symbolName: value.symbolName,
                colorName: value.colorName,
                parentId: value.parentId,
                sortOrder: value.sortOrder,
                isGroup: value.isGroup,
                isTaskCategory: value.isTaskCategory,
                isArchived: value.isArchived,
                createdAt: value.createdAt,
                updatedAt: value.updatedAt
            ))
            report.insertedLifeCategories += 1
        }

        let existingPlanIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedScheduledEvent>()).map(\.id)
        )
        let sourcePlans = try source.fetch(FetchDescriptor<PersistedScheduledEvent>())
        for value in sourcePlans where !existingPlanIDs.contains(value.id) {
            destination.insert(PersistedScheduledEvent(
                id: value.id,
                title: value.title,
                categoryId: value.categoryId,
                startTime: value.startTime,
                endTime: value.endTime,
                isAllDay: value.isAllDay,
                note: value.note,
                locationName: value.locationName,
                repeatRuleRawValue: value.repeatRuleRawValue,
                repeatEndDate: value.repeatEndDate,
                excludedOccurrenceStartTimeValues: value.excludedOccurrenceStartTimeValues,
                customRepeatInterval: value.customRepeatInterval,
                customRepeatUnitRawValue: value.customRepeatUnitRawValue,
                customRepeatWeekdayValues: value.customRepeatWeekdayValues,
                customRepeatMonthDayValues: value.customRepeatMonthDayValues,
                linkedTaskKindRaw: value.linkedTaskKindRaw,
                linkedTaskId: value.linkedTaskId,
                linkedTaskTitleSnapshot: value.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: value.linkedTaskCategoryNameSnapshot,
                linkedTaskDateSnapshot: value.linkedTaskDateSnapshot,
                linkedDeadlineOccurrenceDueDate: value.linkedDeadlineOccurrenceDueDate
            ))
            report.insertedPlans += 1
        }

        let existingActualIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedActualSession>()).map(\.id)
        )
        let sourceActuals = try source.fetch(FetchDescriptor<PersistedActualSession>())
        for value in sourceActuals where !existingActualIDs.contains(value.id) {
            destination.insert(PersistedActualSession(
                id: value.id,
                title: value.title,
                categoryId: value.categoryId,
                startTime: value.startTime,
                endTime: value.endTime,
                note: value.note,
                locationName: value.locationName,
                linkedScheduledEventId: value.linkedScheduledEventId,
                plannedOccurrenceStartTime: value.plannedOccurrenceStartTime,
                plannedOccurrenceEndTime: value.plannedOccurrenceEndTime,
                plannedTitleSnapshot: value.plannedTitleSnapshot,
                plannedCategoryNameSnapshot: value.plannedCategoryNameSnapshot,
                plannedLocationSnapshot: value.plannedLocationSnapshot,
                plannedNoteSnapshot: value.plannedNoteSnapshot,
                linkedTaskKindRaw: value.linkedTaskKindRaw,
                linkedTaskId: value.linkedTaskId,
                linkedTaskTitleSnapshot: value.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: value.linkedTaskCategoryNameSnapshot,
                linkedTaskDateSnapshot: value.linkedTaskDateSnapshot,
                linkedDeadlineOccurrenceDueDate: value.linkedDeadlineOccurrenceDueDate,
                originRawValue: value.originRawValue
            ))
            report.insertedActuals += 1
        }

        let existingDeadlineCategoryIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedDeadlineCategory>()).map(\.id)
        )
        let sourceDeadlineCategories = try source.fetch(
            FetchDescriptor<PersistedDeadlineCategory>()
        )
        for value in sourceDeadlineCategories
        where !existingDeadlineCategoryIDs.contains(value.id) {
            destination.insert(PersistedDeadlineCategory(
                id: value.id,
                name: value.name,
                symbolName: value.symbolName,
                colorName: value.colorName,
                sortOrder: value.sortOrder,
                parentCategoryId: value.parentCategoryId,
                parentId: value.parentId,
                isGroup: value.isGroup,
                isArchived: value.isArchived,
                createdAt: value.createdAt,
                updatedAt: value.updatedAt
            ))
            report.insertedDeadlineCategories += 1
        }

        let existingDeadlineIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedDeadlineItem>()).map(\.id)
        )
        let sourceDeadlines = try source.fetch(FetchDescriptor<PersistedDeadlineItem>())
        for value in sourceDeadlines where !existingDeadlineIDs.contains(value.id) {
            destination.insert(PersistedDeadlineItem(
                id: value.id,
                title: value.title,
                dueDate: value.dueDate,
                categoryId: value.categoryId,
                note: value.note,
                isCompleted: value.isCompleted,
                createdAt: value.createdAt,
                repeatRuleRawValue: value.repeatRuleRawValue,
                completedOccurrenceDueDateValues: value.completedOccurrenceDueDateValues,
                excludedOccurrenceDueDateValues: value.excludedOccurrenceDueDateValues,
                repeatEndDate: value.repeatEndDate,
                customRepeatInterval: value.customRepeatInterval,
                customRepeatUnitRawValue: value.customRepeatUnitRawValue,
                customRepeatWeekdayValues: value.customRepeatWeekdayValues,
                customRepeatMonthDayValues: value.customRepeatMonthDayValues,
                remindAt: value.remindAt,
                reminderNotificationIdentifier: value.reminderNotificationIdentifier,
                reminderScopeRaw: value.reminderScopeRaw,
                reminderOccurrenceDate: value.reminderOccurrenceDate
            ))
            report.insertedDeadlines += 1
        }

        let existingFocusItemIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedFocusItem>()).map(\.idValue)
        )
        let sourceFocusItems = try source.fetch(FetchDescriptor<PersistedFocusItem>())
        for value in sourceFocusItems where !existingFocusItemIDs.contains(value.idValue) {
            destination.insert(PersistedFocusItem(
                idValue: value.idValue,
                title: value.title,
                categoryName: value.categoryName,
                categorySymbolName: value.categorySymbolName,
                categoryColorName: value.categoryColorName,
                sourceKindRawValue: value.sourceKindRawValue,
                timerModeRawValue: value.timerModeRawValue,
                countdownDurationSeconds: value.countdownDurationSeconds,
                isArchived: value.isArchived,
                sortOrder: value.sortOrder,
                createdAt: value.createdAt,
                updatedAt: value.updatedAt,
                linkedTaskKindRaw: value.linkedTaskKindRaw,
                linkedTaskId: value.linkedTaskId,
                linkedTaskTitleSnapshot: value.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: value.linkedTaskCategoryNameSnapshot,
                linkedTaskDateSnapshot: value.linkedTaskDateSnapshot,
                linkedDeadlineOccurrenceDueDate: value.linkedDeadlineOccurrenceDueDate
            ))
            report.insertedFocusItems += 1
        }

        let existingPersonalTaskIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedPersonalTaskItem>()).map(\.idValue)
        )
        let sourcePersonalTasks = try source.fetch(
            FetchDescriptor<PersistedPersonalTaskItem>()
        )
        for value in sourcePersonalTasks where !existingPersonalTaskIDs.contains(value.idValue) {
            destination.insert(PersistedPersonalTaskItem(
                idValue: value.idValue,
                kindRawValue: value.kindRawValue,
                title: value.title,
                note: value.note,
                isCompleted: value.isCompleted,
                isArchived: value.isArchived,
                targetDate: value.targetDate,
                categoryName: value.categoryName,
                colorHex: value.colorHex,
                symbolName: value.symbolName,
                createdAt: value.createdAt,
                updatedAt: value.updatedAt,
                sortOrder: value.sortOrder
            ))
            report.insertedPersonalTasks += 1
        }

        let existingProgressIDs = Set(
            try destination.fetch(
                FetchDescriptor<PersistedPersonalTaskProgressEntry>()
            ).map(\.idValue)
        )
        let sourceProgressEntries = try source.fetch(
            FetchDescriptor<PersistedPersonalTaskProgressEntry>()
        )
        for value in sourceProgressEntries where !existingProgressIDs.contains(value.idValue) {
            destination.insert(PersistedPersonalTaskProgressEntry(
                idValue: value.idValue,
                parentTaskIdValue: value.parentTaskIdValue,
                text: value.text,
                createdAt: value.createdAt,
                updatedAt: value.updatedAt
            ))
            report.insertedPersonalTaskProgressEntries += 1
        }

        let existingMemoIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedTinyTaskItem>()).map(\.id)
        )
        let sourceMemos = try source.fetch(FetchDescriptor<PersistedTinyTaskItem>())
        for value in sourceMemos where !existingMemoIDs.contains(value.id) {
            destination.insert(PersistedTinyTaskItem(
                id: value.id,
                title: value.title,
                targetDate: value.targetDate,
                rangeStartDate: value.rangeStartDate,
                targetTime: value.targetTime,
                rangeStartTime: value.rangeStartTime,
                remindAt: value.remindAt,
                reminderNotificationIdentifier: value.reminderNotificationIdentifier,
                isHighImportance: value.isHighImportance,
                createdAt: value.createdAt,
                completedAt: value.completedAt,
                sortOrder: value.sortOrder,
                isArchived: value.isArchived
            ))
            report.insertedMemos += 1
        }

        let existingSharedFocusIDs = Set(
            try destination.fetch(
                FetchDescriptor<PersistedSharedFocusSession>()
            ).map(\.idValue)
        )
        let sourceSharedFocusSessions = try source.fetch(
            FetchDescriptor<PersistedSharedFocusSession>()
        )
        for value in sourceSharedFocusSessions
        where !existingSharedFocusIDs.contains(value.idValue) {
            destination.insert(PersistedSharedFocusSession(snapshot: value.snapshot))
            report.insertedSharedFocusSessions += 1
        }

        var seenMatrixIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedMatrix>()).map(\.id)
        )
        let sourceMatrices = try source.fetch(FetchDescriptor<PersistedMatrix>())
        for value in sourceMatrices where !seenMatrixIDs.contains(value.id) {
            let recoveredMatrix = PersistedMatrix(
                id: value.id,
                name: value.name,
                startDate: value.startDate,
                endDateExclusive: value.endDateExclusive,
                createdAt: value.createdAt,
                updatedAt: value.updatedAt
            )
            recoveredMatrix.periodGenerationModeRawValue = value.periodGenerationModeRawValue
            recoveredMatrix.periodFixedDayCount = value.periodFixedDayCount
            recoveredMatrix.showPeriodDateRanges = value.showPeriodDateRanges
            destination.insert(recoveredMatrix)
            seenMatrixIDs.insert(value.id)
            report.insertedMatrices += 1
        }

        var seenMatrixPeriodIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedMatrixPeriod>()).map(\.id)
        )
        let sourceMatrixPeriods = try source.fetch(FetchDescriptor<PersistedMatrixPeriod>())
        for value in sourceMatrixPeriods where !seenMatrixPeriodIDs.contains(value.id) {
            destination.insert(PersistedMatrixPeriod(
                id: value.id,
                matrixId: value.matrixId,
                title: value.title,
                startDate: value.startDate,
                endDateExclusive: value.endDateExclusive,
                sortOrder: value.sortOrder,
                createdAt: value.createdAt,
                updatedAt: value.updatedAt
            ))
            seenMatrixPeriodIDs.insert(value.id)
            report.insertedMatrixPeriods += 1
        }

        var seenMatrixRowIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedMatrixRow>()).map(\.id)
        )
        let sourceMatrixRows = try source.fetch(FetchDescriptor<PersistedMatrixRow>())
        for value in sourceMatrixRows where !seenMatrixRowIDs.contains(value.id) {
            destination.insert(PersistedMatrixRow(
                id: value.id,
                matrixId: value.matrixId,
                name: value.name,
                lifeCategoryId: value.lifeCategoryId,
                sortOrder: value.sortOrder,
                createdAt: value.createdAt,
                updatedAt: value.updatedAt
            ))
            seenMatrixRowIDs.insert(value.id)
            report.insertedMatrixRows += 1
        }

        var seenMatrixItemIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedMatrixItem>()).map(\.id)
        )
        let sourceMatrixItems = try source.fetch(FetchDescriptor<PersistedMatrixItem>())
        for value in sourceMatrixItems where !seenMatrixItemIDs.contains(value.id) {
            let recoveredItem = PersistedMatrixItem(
                id: value.id,
                matrixId: value.matrixId,
                rowId: value.rowId,
                lifeCategoryId: value.lifeCategoryId,
                currentPeriodId: value.currentPeriodId,
                originalPeriodId: value.originalPeriodId,
                placementStartDate: value.placementStartDate,
                placementEndDateExclusive: value.placementEndDateExclusive,
                title: value.title,
                note: value.note,
                status: value.status,
                source: value.source,
                needsPlacementReason: value.needsPlacementReason,
                completedAt: value.completedAt,
                sortOrder: value.sortOrder,
                createdAt: value.createdAt,
                updatedAt: value.updatedAt
            )
            recoveredItem.statusRawValue = value.statusRawValue
            recoveredItem.sourceRawValue = value.sourceRawValue
            recoveredItem.needsPlacementReasonRawValue = value.needsPlacementReasonRawValue
            destination.insert(recoveredItem)
            seenMatrixItemIDs.insert(value.id)
            report.insertedMatrixItems += 1
        }

        var seenMatrixTransitionIDs = Set(
            try destination.fetch(FetchDescriptor<PersistedMatrixTransition>()).map(\.id)
        )
        let sourceMatrixTransitions = try source.fetch(
            FetchDescriptor<PersistedMatrixTransition>()
        )
        for value in sourceMatrixTransitions
        where !seenMatrixTransitionIDs.contains(value.id) {
            let recoveredTransition = PersistedMatrixTransition(
                id: value.id,
                matrixId: value.matrixId,
                itemId: value.itemId,
                fromPeriodId: value.fromPeriodId,
                toPeriodId: value.toPeriodId,
                reason: value.reason,
                resultingStatus: value.resultingStatus,
                idempotencyKey: value.idempotencyKey,
                occurredAt: value.occurredAt
            )
            recoveredTransition.reasonRawValue = value.reasonRawValue
            recoveredTransition.resultingStatusRawValue = value.resultingStatusRawValue
            destination.insert(recoveredTransition)
            seenMatrixTransitionIDs.insert(value.id)
            report.insertedMatrixTransitions += 1
        }

        if report.totalInserted > 0 {
            try destination.save()
        }

        let verification = ModelContext(activeContainer)
        let verifiedLifeCategoryIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedLifeCategory>()).map(\.id)
        )
        let verifiedPlanIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedScheduledEvent>()).map(\.id)
        )
        let verifiedActualIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedActualSession>()).map(\.id)
        )
        let verifiedDeadlineCategoryIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedDeadlineCategory>()).map(\.id)
        )
        let verifiedDeadlineIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedDeadlineItem>()).map(\.id)
        )
        let verifiedFocusItemIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedFocusItem>()).map(\.idValue)
        )
        let verifiedPersonalTaskIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedPersonalTaskItem>()).map(\.idValue)
        )
        let verifiedProgressIDs = Set(
            try verification.fetch(
                FetchDescriptor<PersistedPersonalTaskProgressEntry>()
            ).map(\.idValue)
        )
        let verifiedMemoIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedTinyTaskItem>()).map(\.id)
        )
        let verifiedSharedFocusIDs = Set(
            try verification.fetch(
                FetchDescriptor<PersistedSharedFocusSession>()
            ).map(\.idValue)
        )
        let verifiedMatrixIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedMatrix>()).map(\.id)
        )
        let verifiedMatrixPeriodIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedMatrixPeriod>()).map(\.id)
        )
        let verifiedMatrixRowIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedMatrixRow>()).map(\.id)
        )
        let verifiedMatrixItemIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedMatrixItem>()).map(\.id)
        )
        let verifiedMatrixTransitionIDs = Set(
            try verification.fetch(FetchDescriptor<PersistedMatrixTransition>()).map(\.id)
        )
        guard Set(sourceLifeCategories.map(\.id)).isSubset(of: verifiedLifeCategoryIDs),
              Set(sourcePlans.map(\.id)).isSubset(of: verifiedPlanIDs),
              Set(sourceActuals.map(\.id)).isSubset(of: verifiedActualIDs),
              Set(sourceDeadlineCategories.map(\.id)).isSubset(of: verifiedDeadlineCategoryIDs),
              Set(sourceDeadlines.map(\.id)).isSubset(of: verifiedDeadlineIDs),
              Set(sourceFocusItems.map(\.idValue)).isSubset(of: verifiedFocusItemIDs),
              Set(sourcePersonalTasks.map(\.idValue)).isSubset(of: verifiedPersonalTaskIDs),
              Set(sourceProgressEntries.map(\.idValue)).isSubset(of: verifiedProgressIDs),
              Set(sourceMemos.map(\.id)).isSubset(of: verifiedMemoIDs),
              Set(sourceSharedFocusSessions.map(\.idValue)).isSubset(of: verifiedSharedFocusIDs),
              Set(sourceMatrices.map(\.id)).isSubset(of: verifiedMatrixIDs),
              Set(sourceMatrixPeriods.map(\.id)).isSubset(of: verifiedMatrixPeriodIDs),
              Set(sourceMatrixRows.map(\.id)).isSubset(of: verifiedMatrixRowIDs),
              Set(sourceMatrixItems.map(\.id)).isSubset(of: verifiedMatrixItemIDs),
              Set(sourceMatrixTransitions.map(\.id)).isSubset(of: verifiedMatrixTransitionIDs)
        else {
            throw DetachedStoreRecoveryError.verificationFailed
        }
        return report
    }

    #if DEBUG
    private static func runStoreSplitSelfTest() throws {
        let passedMarkerDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0].appendingPathComponent("DayTimeline/StoreSplitSelfTest", isDirectory: true)
        try FileManager.default.createDirectory(
            at: passedMarkerDirectory,
            withIntermediateDirectories: true
        )
        let passedMarkerURL = passedMarkerDirectory.appendingPathComponent("SELF_TEST_PASSED")
        if FileManager.default.fileExists(atPath: passedMarkerURL.path) {
            try FileManager.default.removeItem(at: passedMarkerURL)
        }

        let testDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DayTimelineStoreSplitSelfTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: testDirectory,
            withIntermediateDirectories: true
        )
        let testStoreURL = testDirectory.appendingPathComponent("default.store")
        let expectedCategoryID = UUID()
        let expectedMemoID = UUID()
        let expectedTimerID = "store-split-self-test-timer"

        try autoreleasepool {
            let configuration = ModelConfiguration(
                schema: legacySchema,
                url: testStoreURL,
                cloudKitDatabase: .none
            )
            let container = try ModelContainer(
                for: legacySchema,
                configurations: [configuration]
            )
            container.mainContext.insert(
                PersistedLifeCategory(
                    id: expectedCategoryID,
                    name: "Migration Test",
                    symbolName: "checkmark",
                    colorName: "blue",
                    sortOrder: 0
                )
            )
            container.mainContext.insert(
                PersistedTinyTaskItem(
                    id: expectedMemoID,
                    title: "Migration Test Memo",
                    targetDate: .now,
                    sortOrder: 0
                )
            )
            container.mainContext.insert(
                PersistedActiveTimer(
                    idValue: expectedTimerID,
                    modeRawValue: FocusTimerMode.stopwatch.rawValue,
                    title: "Migration Test Timer",
                    startedAt: .now,
                    stateRawValue: FocusTimerState.running.rawValue
                )
            )
            try container.mainContext.save()
        }

        let backupTestLocalStoreURL = testDirectory.appendingPathComponent(
            "BackupTestLocal.store"
        )
        let backupTestPayload = Data("local-store-backup-test".utf8)
        try backupTestPayload.write(to: backupTestLocalStoreURL, options: .atomic)
        let backupTestDirectory = testDirectory.appendingPathComponent(
            "PreCloudBackupTest",
            isDirectory: true
        )
        try backupStoreFiles(
            storeURLs: [testStoreURL, backupTestLocalStoreURL],
            to: backupTestDirectory
        )
        let backedUpSyncedStoreURL = backupTestDirectory.appendingPathComponent(
            testStoreURL.lastPathComponent
        )
        let backedUpLocalStoreURL = backupTestDirectory.appendingPathComponent(
            backupTestLocalStoreURL.lastPathComponent
        )
        guard FileManager.default.fileExists(atPath: backedUpSyncedStoreURL.path),
              try Data(contentsOf: backedUpLocalStoreURL) == backupTestPayload
        else {
            throw StoreSplitSelfTestError.preCloudBackup
        }

        let snapshots = try loadOrCreateTimerSnapshots(legacyStoreURL: testStoreURL)
        let splitContainer = try makeSplitContainer(
            synchronizedStoreURL: testStoreURL,
            localStoreURL: localStoreURL(for: testStoreURL)
        )
        try restoreTimerSnapshots(snapshots, into: splitContainer.mainContext)

        let categories = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedLifeCategory>()
        )
        let memos = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedTinyTaskItem>()
        )
        let timers = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedActiveTimer>()
        )

        guard categories.filter({ $0.id == expectedCategoryID }).count == 1,
              memos.filter({ $0.id == expectedMemoID }).count == 1,
              timers.filter({ $0.idValue == expectedTimerID }).count == 1
        else {
            throw StoreSplitSelfTestError.missingMigratedData
        }

        let detachedStoreURL = testDirectory.appendingPathComponent("detached.store")
        let detachedMemoID = UUID()
        let detachedPlanID = UUID()
        try autoreleasepool {
            let configuration = ModelConfiguration(
                "DetachedRecoverySource",
                schema: synchronizedSchema,
                url: detachedStoreURL,
                cloudKitDatabase: .none
            )
            let sourceContainer = try ModelContainer(
                for: synchronizedSchema,
                configurations: [configuration]
            )
            sourceContainer.mainContext.insert(
                PersistedTinyTaskItem(
                    id: expectedMemoID,
                    title: "Detached Must Not Replace Active",
                    sortOrder: 0
                )
            )
            sourceContainer.mainContext.insert(
                PersistedTinyTaskItem(
                    id: detachedMemoID,
                    title: "Detached Missing Memo",
                    sortOrder: 1
                )
            )
            sourceContainer.mainContext.insert(
                PersistedScheduledEvent(
                    id: detachedPlanID,
                    title: "Detached Missing Plan",
                    categoryId: expectedCategoryID,
                    startTime: Date(timeIntervalSinceReferenceDate: 800_000_000),
                    endTime: Date(timeIntervalSinceReferenceDate: 800_003_600)
                )
            )
            try sourceContainer.mainContext.save()
        }

        let detachedSnapshotDirectory = testDirectory.appendingPathComponent(
            "DetachedSnapshot",
            isDirectory: true
        )
        let mergeReport = try mergeMissingSyncedRecords(
            from: detachedStoreURL,
            into: splitContainer,
            snapshotDirectory: detachedSnapshotDirectory
        )
        let recoveredMemos = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedTinyTaskItem>()
        )
        let recoveredPlans = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedScheduledEvent>()
        )
        guard mergeReport.insertedMemos == 1,
              mergeReport.insertedPlans == 1,
              recoveredMemos.first(where: { $0.id == expectedMemoID })?.title
                == "Migration Test Memo",
              recoveredMemos.contains(where: { $0.id == detachedMemoID }),
              recoveredPlans.contains(where: { $0.id == detachedPlanID })
        else {
            throw StoreSplitSelfTestError.detachedStoreRecovery
        }

        let repeatedMergeReport = try mergeMissingSyncedRecords(
            from: detachedStoreURL,
            into: splitContainer,
            snapshotDirectory: testDirectory.appendingPathComponent(
                "DetachedSnapshotRepeat",
                isDirectory: true
            )
        )
        guard repeatedMergeReport.totalInserted == 0 else {
            throw StoreSplitSelfTestError.detachedStoreRecoveryIdempotence
        }

        let importedMemoID = UUID()
        try autoreleasepool {
            let importContainer = try makeSplitContainer(
                synchronizedStoreURL: testStoreURL,
                localStoreURL: localStoreURL(for: testStoreURL)
            )
            let importContext = ModelContext(importContainer)
            importContext.insert(
                PersistedTinyTaskItem(
                    id: importedMemoID,
                    title: "Imported After Launch",
                    targetDate: .now,
                    sortOrder: 1
                )
            )
            try importContext.save()
        }

        let listImportedMemo = DayTimelineCommandRequest(
            id: UUID(),
            command: .list,
            kind: .tinyTask,
            itemID: nil,
            title: nil,
            start: nil,
            end: nil,
            due: nil,
            categoryName: nil,
            note: nil,
            taskKind: nil,
            countdownSeconds: nil,
            confirmationToken: nil
        )
        let importedMemoResponse = DayTimelineCommandInbox.execute(
            listImportedMemo,
            in: splitContainer
        )
        guard importedMemoResponse.success,
              importedMemoResponse.items.contains(where: {
                  $0.id == importedMemoID.uuidString
              })
        else {
            throw StoreSplitSelfTestError.commandBridgeFreshContext
        }

        var updateImportedMemo = listImportedMemo
        updateImportedMemo.id = UUID()
        updateImportedMemo.command = .update
        updateImportedMemo.itemID = importedMemoID.uuidString
        updateImportedMemo.title = "Imported And Updated"
        let updatedMemoResponse = DayTimelineCommandInbox.execute(
            updateImportedMemo,
            in: splitContainer
        )
        let verificationContext = ModelContext(splitContainer)
        let verifiedImportedMemo = try verificationContext.fetch(
            FetchDescriptor<PersistedTinyTaskItem>()
        ).first(where: { $0.id == importedMemoID })
        guard updatedMemoResponse.success,
              updatedMemoResponse.items.first?.title == "Imported And Updated",
              verifiedImportedMemo?.title == "Imported And Updated"
        else {
            throw StoreSplitSelfTestError.commandBridgeWriteVerification
        }

        let confirmationPendingID = UUID()
        let categoryMigrationTemplateID = UUID()
        let canonicalIPhoneCategoryID = UUID()
        let duplicateIPhoneCategoryID = UUID()
        let categoryReferenceEventID = UUID()
        let categoryReferenceSessionID = UUID()
        let canonicalDeadlineCategoryID = UUID()
        let duplicateDeadlineCategoryID = UUID()
        let categoryReferenceDeadlineID = UUID()
        let confirmationStart = Date(timeIntervalSinceReferenceDate: 800_100_000)
        let confirmationEnd = confirmationStart.addingTimeInterval(600)
        let canonicalCreatedAt = confirmationStart.addingTimeInterval(-120)
        let duplicateCreatedAt = confirmationStart.addingTimeInterval(-60)
        splitContainer.mainContext.insert(
            PersistedLifeCategory(
                id: canonicalIPhoneCategoryID,
                name: AppCaptureDefaults.categoryName,
                symbolName: AppCaptureDefaults.categorySymbolName,
                colorName: AppCaptureDefaults.categoryColorName,
                sortOrder: 8,
                createdAt: canonicalCreatedAt,
                updatedAt: canonicalCreatedAt
            )
        )
        splitContainer.mainContext.insert(
            PersistedLifeCategory(
                id: duplicateIPhoneCategoryID,
                name: AppCaptureDefaults.categoryName,
                symbolName: AppCaptureDefaults.categorySymbolName,
                colorName: AppCaptureDefaults.categoryColorName,
                sortOrder: 8,
                createdAt: duplicateCreatedAt,
                updatedAt: duplicateCreatedAt
            )
        )
        splitContainer.mainContext.insert(
            PersistedLifeCategory(
                name: "User Duplicate",
                symbolName: "star",
                colorName: "pink",
                sortOrder: 30
            )
        )
        splitContainer.mainContext.insert(
            PersistedLifeCategory(
                name: "User Duplicate",
                symbolName: "star.fill",
                colorName: "purple",
                sortOrder: 31
            )
        )
        splitContainer.mainContext.insert(
            PersistedScheduledEvent(
                id: categoryReferenceEventID,
                title: "Category Reference Event",
                categoryId: duplicateIPhoneCategoryID,
                startTime: confirmationStart,
                endTime: confirmationEnd
            )
        )
        splitContainer.mainContext.insert(
            PersistedActualSession(
                id: categoryReferenceSessionID,
                title: "Category Reference Session",
                categoryId: duplicateIPhoneCategoryID,
                startTime: confirmationStart,
                endTime: confirmationEnd,
                originRawValue: "preparationTest"
            )
        )
        splitContainer.mainContext.insert(
            PersistedDeadlineCategory(
                id: canonicalDeadlineCategoryID,
                name: "Other",
                symbolName: "circle",
                colorName: "gray",
                sortOrder: 6,
                createdAt: canonicalCreatedAt,
                updatedAt: canonicalCreatedAt
            )
        )
        splitContainer.mainContext.insert(
            PersistedDeadlineCategory(
                id: duplicateDeadlineCategoryID,
                name: "Other",
                symbolName: "circle",
                colorName: "gray",
                sortOrder: 6,
                createdAt: duplicateCreatedAt,
                updatedAt: duplicateCreatedAt
            )
        )
        splitContainer.mainContext.insert(
            PersistedDeadlineItem(
                id: categoryReferenceDeadlineID,
                title: "Category Reference Deadline",
                dueDate: confirmationEnd,
                categoryId: duplicateDeadlineCategoryID,
                note: "",
                isCompleted: false,
                createdAt: confirmationStart
            )
        )
        splitContainer.mainContext.insert(
            PersistedPendingAppSession(
                id: confirmationPendingID,
                templateId: UUID(),
                titleSnapshot: "Confirmation Test",
                symbolNameSnapshot: "app.fill",
                colorNameSnapshot: "blue",
                categoryIdSnapshot: duplicateIPhoneCategoryID,
                startAt: confirmationStart,
                endAt: confirmationEnd,
                state: .ready
            )
        )
        splitContainer.mainContext.insert(
            PersistedAppCaptureTemplate(
                id: categoryMigrationTemplateID,
                name: "Category Migration Test",
                categoryId: duplicateIPhoneCategoryID
            )
        )
        try splitContainer.mainContext.save()

        let confirmationStore = CalendarStore(modelContext: splitContainer.mainContext)
        guard let confirmationCategory = confirmationStore.categories.first(where: {
            $0.id == expectedCategoryID
        }) else {
            throw StoreSplitSelfTestError.appCaptureConfirmation
        }
        let iPhoneCategories = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedLifeCategory>()
        ).filter { $0.name == AppCaptureDefaults.categoryName }
        let migratedTemplates = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedAppCaptureTemplate>()
        ).filter { $0.id == categoryMigrationTemplateID }
        let migratedPending = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        ).first { $0.id == confirmationPendingID }
        let categoryReferenceEvent = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedScheduledEvent>()
        ).first { $0.id == categoryReferenceEventID }
        let categoryReferenceSession = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedActualSession>()
        ).first { $0.id == categoryReferenceSessionID }
        let otherDeadlineCategories = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedDeadlineCategory>()
        ).filter { $0.name == "Other" && $0.parentId == nil }
        let categoryReferenceDeadline = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedDeadlineItem>()
        ).first { $0.id == categoryReferenceDeadlineID }
        let userDuplicateCategories = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedLifeCategory>()
        ).filter { $0.name == "User Duplicate" }
        guard iPhoneCategories.count == 1,
              iPhoneCategories[0].id == canonicalIPhoneCategoryID,
              migratedTemplates.count == 1,
              migratedTemplates[0].categoryId == canonicalIPhoneCategoryID,
              migratedPending?.categoryIdSnapshot == canonicalIPhoneCategoryID,
              categoryReferenceEvent?.categoryId == canonicalIPhoneCategoryID,
              categoryReferenceSession?.categoryId == canonicalIPhoneCategoryID,
              otherDeadlineCategories.count == 1,
              otherDeadlineCategories[0].id == canonicalDeadlineCategoryID,
              categoryReferenceDeadline?.categoryId == canonicalDeadlineCategoryID,
              userDuplicateCategories.count == 2
        else {
            throw StoreSplitSelfTestError.categoryReconciliation
        }
        try confirmationStore.confirmAppCaptureSession(
            id: confirmationPendingID,
            title: "Confirmation Test",
            startTime: confirmationStart,
            endTime: confirmationEnd,
            category: confirmationCategory
        )
        try confirmationStore.confirmAppCaptureSession(
            id: confirmationPendingID,
            title: "Confirmation Test",
            startTime: confirmationStart,
            endTime: confirmationEnd,
            category: confirmationCategory
        )

        let mergePendingID = UUID()
        let mergeStart = confirmationEnd.addingTimeInterval(120)
        let mergeEnd = mergeStart.addingTimeInterval(300)
        let separatePendingID = UUID()
        let separateStart = mergeEnd.addingTimeInterval(181)
        let separateEnd = separateStart.addingTimeInterval(300)
        splitContainer.mainContext.insert(
            PersistedPendingAppSession(
                id: mergePendingID,
                templateId: UUID(),
                titleSnapshot: "Confirmation Test",
                symbolNameSnapshot: "app.fill",
                colorNameSnapshot: "blue",
                startAt: mergeStart,
                endAt: mergeEnd,
                state: .ready
            )
        )
        splitContainer.mainContext.insert(
            PersistedPendingAppSession(
                id: separatePendingID,
                templateId: UUID(),
                titleSnapshot: "Confirmation Test",
                symbolNameSnapshot: "app.fill",
                colorNameSnapshot: "blue",
                startAt: separateStart,
                endAt: separateEnd,
                state: .ready
            )
        )
        try splitContainer.mainContext.save()
        try confirmationStore.confirmAppCaptureSession(
            id: mergePendingID,
            title: "Confirmation Test",
            startTime: mergeStart,
            endTime: mergeEnd,
            category: confirmationCategory
        )
        try confirmationStore.confirmAppCaptureSession(
            id: separatePendingID,
            title: "Confirmation Test",
            startTime: separateStart,
            endTime: separateEnd,
            category: confirmationCategory
        )

        let confirmedActualSessions = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedActualSession>()
        ).filter { $0.originRawValue == "appCapture" }
        let confirmedPendingSessions = try splitContainer.mainContext.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        ).filter {
            [confirmationPendingID, mergePendingID, separatePendingID].contains($0.id)
        }
        let mergedActual = confirmedActualSessions.first { $0.id == confirmationPendingID }
        let mergedPending = confirmedPendingSessions.first { $0.id == mergePendingID }
        let separatePending = confirmedPendingSessions.first { $0.id == separatePendingID }
        guard confirmedActualSessions.count == 2,
              confirmedPendingSessions.count == 3,
              confirmedPendingSessions.allSatisfy({ $0.state == .confirmed }),
              mergedActual?.startTime == confirmationStart,
              mergedActual?.endTime == mergeEnd,
              mergedPending?.confirmedActualSessionId == confirmationPendingID,
              separatePending?.confirmedActualSessionId == separatePendingID
        else {
            throw StoreSplitSelfTestError.appCaptureConfirmation
        }

        try runCommandInterfaceSelfTest(in: splitContainer)
        try runAppCaptureSelfTest()
        try runTimerSegmentSelfTest()

        try Data("passed".utf8).write(to: passedMarkerURL, options: .atomic)
        print("DayTimeline store split and app capture self-tests passed")
    }

    private static func runCommandInterfaceSelfTest(in container: ModelContainer) throws {
        let context = ModelContext(container)
        let studyID = UUID()
        let courseID = UUID()
        let repeatingPlanID = UUID()
        let firstOccurrence = Date(timeIntervalSinceReferenceDate: 810_000_000)
        context.insert(
            PersistedLifeCategory(
                id: studyID,
                name: "Command Study",
                symbolName: "book.closed",
                colorName: "blue",
                sortOrder: 100,
                isGroup: true
            )
        )
        context.insert(
            PersistedLifeCategory(
                id: courseID,
                name: "ST3131 Command",
                symbolName: "function",
                colorName: "indigo",
                parentId: studyID,
                sortOrder: 101,
                isTaskCategory: true
            )
        )
        context.insert(
            PersistedScheduledEvent(
                id: repeatingPlanID,
                title: "Command Weekly Lecture",
                categoryId: courseID,
                startTime: firstOccurrence,
                endTime: firstOccurrence.addingTimeInterval(3_600),
                repeatRuleRawValue: EventRepeatRule.weekly.rawValue
            )
        )
        try context.save()

        func request(_ command: DayTimelineCommandName) -> DayTimelineCommandRequest {
            DayTimelineCommandRequest(
                id: UUID(),
                command: command,
                kind: nil,
                itemID: nil,
                title: nil,
                start: nil,
                end: nil,
                due: nil,
                categoryName: nil,
                note: nil,
                taskKind: nil,
                countdownSeconds: nil,
                confirmationToken: nil
            )
        }

        var listCategories = request(.listCategories)
        listCategories.includeArchived = false
        let listedCategories = DayTimelineCommandInbox.execute(listCategories, in: container)
        guard listedCategories.success,
              listedCategories.categories.contains(where: { $0.id == studyID.uuidString }),
              listedCategories.categories.contains(where: {
                  $0.id == courseID.uuidString
                      && $0.displayName == "Command Study / ST3131 Command"
              }),
              listedCategories.categories.contains(where: { $0.domain == .deadline })
        else {
            throw StoreSplitSelfTestError.commandCategoryInterface
        }

        var createCategory = request(.createCategory)
        createCategory.categoryDomain = .life
        createCategory.name = "Research Command"
        createCategory.parentCategoryID = studyID.uuidString
        createCategory.symbolName = "flask"
        createCategory.colorName = "teal"
        createCategory.isTaskCategory = true
        let createdCategory = DayTimelineCommandInbox.execute(createCategory, in: container)
        guard createdCategory.success,
              let createdCategoryID = createdCategory.categories.first?.id
        else {
            throw StoreSplitSelfTestError.commandCategoryInterface
        }

        var updateCategory = request(.updateCategory)
        updateCategory.categoryDomain = .life
        updateCategory.itemID = createdCategoryID
        updateCategory.name = "Research Projects Command"
        updateCategory.colorName = "purple"
        let updatedCategory = DayTimelineCommandInbox.execute(updateCategory, in: container)
        guard updatedCategory.success,
              updatedCategory.categories.first?.name == "Research Projects Command",
              updatedCategory.categories.first?.colorName == "purple"
        else {
            throw StoreSplitSelfTestError.commandCategoryInterface
        }

        var protectedParentDelete = request(.prepareDeleteCategory)
        protectedParentDelete.categoryDomain = .life
        protectedParentDelete.itemID = studyID.uuidString
        guard !DayTimelineCommandInbox.execute(protectedParentDelete, in: container).success else {
            throw StoreSplitSelfTestError.commandCategoryInterface
        }

        var prepareCategoryDelete = request(.prepareDeleteCategory)
        prepareCategoryDelete.categoryDomain = .life
        prepareCategoryDelete.itemID = createdCategoryID
        let preparedCategoryDelete = DayTimelineCommandInbox.execute(
            prepareCategoryDelete,
            in: container
        )
        guard preparedCategoryDelete.success,
              let categoryToken = preparedCategoryDelete.confirmationToken
        else {
            throw StoreSplitSelfTestError.commandCategoryInterface
        }
        var confirmCategoryDelete = request(.confirmDeleteCategory)
        confirmCategoryDelete.categoryDomain = .life
        confirmCategoryDelete.itemID = createdCategoryID
        confirmCategoryDelete.confirmationToken = categoryToken
        guard DayTimelineCommandInbox.execute(confirmCategoryDelete, in: container).success else {
            throw StoreSplitSelfTestError.commandCategoryInterface
        }
        let archivedCategory = try ModelContext(container).fetch(
            FetchDescriptor<PersistedLifeCategory>()
        ).first(where: { $0.id.uuidString == createdCategoryID })
        guard archivedCategory?.isArchived == true else {
            throw StoreSplitSelfTestError.commandCategoryInterface
        }

        var createDDL = request(.create)
        createDDL.kind = .ddl
        createDDL.title = "Command Course DDL"
        createDDL.due = DayTimelineCommandValidator.formatter.string(
            from: firstOccurrence.addingTimeInterval(86_400)
        )
        createDDL.categoryName = "ST3131 Command"
        let createdDDL = DayTimelineCommandInbox.execute(createDDL, in: container)
        guard createdDDL.success,
              createdDDL.items.first?.categoryID == courseID.uuidString,
              createdDDL.items.first?.categoryName == "Command Study / ST3131 Command"
        else {
            throw StoreSplitSelfTestError.commandCategoryInterface
        }

        let rangeEnd = firstOccurrence.addingTimeInterval(22 * 86_400)
        var listOccurrences = request(.listPlanOccurrences)
        listOccurrences.seriesID = repeatingPlanID.uuidString
        listOccurrences.rangeStart = DayTimelineCommandValidator.formatter.string(
            from: firstOccurrence.addingTimeInterval(-1)
        )
        listOccurrences.rangeEnd = DayTimelineCommandValidator.formatter.string(from: rangeEnd)
        let occurrencesBefore = DayTimelineCommandInbox.execute(listOccurrences, in: container)
        guard occurrencesBefore.success,
              occurrencesBefore.items.count == 4,
              let occurrenceToDelete = occurrencesBefore.items.dropFirst().first?.occurrenceStart
        else {
            throw StoreSplitSelfTestError.commandOccurrenceInterface
        }

        var prepareOccurrenceDelete = request(.prepareDeletePlanOccurrence)
        prepareOccurrenceDelete.seriesID = repeatingPlanID.uuidString
        prepareOccurrenceDelete.occurrenceStart = occurrenceToDelete
        let preparedOccurrenceDelete = DayTimelineCommandInbox.execute(
            prepareOccurrenceDelete,
            in: container
        )
        guard preparedOccurrenceDelete.success,
              let occurrenceToken = preparedOccurrenceDelete.confirmationToken
        else {
            throw StoreSplitSelfTestError.commandOccurrenceInterface
        }
        var confirmOccurrenceDelete = request(.confirmDeletePlanOccurrence)
        confirmOccurrenceDelete.seriesID = repeatingPlanID.uuidString
        confirmOccurrenceDelete.occurrenceStart = occurrenceToDelete
        confirmOccurrenceDelete.confirmationToken = occurrenceToken
        guard DayTimelineCommandInbox.execute(confirmOccurrenceDelete, in: container).success else {
            throw StoreSplitSelfTestError.commandOccurrenceInterface
        }
        let occurrencesAfter = DayTimelineCommandInbox.execute(listOccurrences, in: container)
        let persistedSeries = try ModelContext(container).fetch(
            FetchDescriptor<PersistedScheduledEvent>()
        ).first(where: { $0.id == repeatingPlanID })
        guard occurrencesAfter.success,
              occurrencesAfter.items.count == 3,
              persistedSeries != nil,
              persistedSeries?.excludedOccurrenceStartTimeValues.count == 1
        else {
            throw StoreSplitSelfTestError.commandOccurrenceInterface
        }

        let cutoffDate = firstOccurrence.addingTimeInterval(15 * 86_400)
        var endSeries = request(.endPlanSeriesFrom)
        endSeries.seriesID = repeatingPlanID.uuidString
        endSeries.cutoffDate = DayTimelineCommandValidator.formatter.string(from: cutoffDate)
        let endedSeries = DayTimelineCommandInbox.execute(endSeries, in: container)
        let occurrencesAfterCutoff = DayTimelineCommandInbox.execute(
            listOccurrences,
            in: container
        )
        let persistedSeriesAfterCutoff = try ModelContext(container).fetch(
            FetchDescriptor<PersistedScheduledEvent>()
        ).first(where: { $0.id == repeatingPlanID })
        guard endedSeries.success,
              endedSeries.items.first?.repeatEndDate == endSeries.cutoffDate,
              occurrencesAfterCutoff.success,
              occurrencesAfterCutoff.items.count == 2,
              persistedSeriesAfterCutoff?.repeatEndDate == cutoffDate
        else {
            throw StoreSplitSelfTestError.commandOccurrenceInterface
        }

        var laterCutoff = endSeries
        laterCutoff.id = UUID()
        laterCutoff.cutoffDate = DayTimelineCommandValidator.formatter.string(
            from: cutoffDate.addingTimeInterval(7 * 86_400)
        )
        let unchangedSeries = DayTimelineCommandInbox.execute(laterCutoff, in: container)
        guard unchangedSeries.success,
              unchangedSeries.items.first?.repeatEndDate == endSeries.cutoffDate
        else {
            throw StoreSplitSelfTestError.commandOccurrenceInterface
        }
    }

    private static func runAppCaptureSelfTest() throws {
        let schema = Schema([
            PersistedAppCaptureTemplate.self,
            PersistedAppCaptureEvent.self,
            PersistedPendingAppSession.self,
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: schema,
            configurations: [configuration]
        )
        let context = container.mainContext
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)

        let normal = PersistedAppCaptureTemplate(name: "Normal", minimumDurationSeconds: 60)
        let switched = PersistedAppCaptureTemplate(name: "Switched", minimumDurationSeconds: 60)
        let destination = PersistedAppCaptureTemplate(name: "Destination", minimumDurationSeconds: 60)
        let missingStart = PersistedAppCaptureTemplate(name: "Missing Start", minimumDurationSeconds: 60)
        let missingStop = PersistedAppCaptureTemplate(name: "Missing Stop", minimumDurationSeconds: 60)
        let tooShort = PersistedAppCaptureTemplate(name: "Too Short", minimumDurationSeconds: 60)

        [normal, switched, destination, missingStart, missingStop, tooShort].forEach(context.insert)

        try AppCaptureReconciler.recordEvent(
            template: normal,
            kind: .opened,
            at: base,
            source: .manualTest,
            in: context
        )
        try AppCaptureReconciler.recordEvent(
            template: normal,
            kind: .opened,
            at: base.addingTimeInterval(1),
            source: .manualTest,
            in: context
        )
        try AppCaptureReconciler.recordEvent(
            template: normal,
            kind: .closed,
            at: base.addingTimeInterval(600),
            source: .manualTest,
            in: context
        )

        try AppCaptureReconciler.recordEvent(
            template: switched,
            kind: .opened,
            at: base.addingTimeInterval(1_000),
            source: .manualTest,
            in: context
        )
        try AppCaptureReconciler.recordEvent(
            template: destination,
            kind: .opened,
            at: base.addingTimeInterval(1_300),
            source: .manualTest,
            in: context
        )
        try AppCaptureReconciler.recordEvent(
            template: destination,
            kind: .closed,
            at: base.addingTimeInterval(1_420),
            source: .manualTest,
            in: context
        )

        try AppCaptureReconciler.recordEvent(
            template: missingStart,
            kind: .closed,
            at: base.addingTimeInterval(2_000),
            source: .manualTest,
            in: context
        )
        try AppCaptureReconciler.recordEvent(
            template: missingStop,
            kind: .opened,
            at: base.addingTimeInterval(3_000),
            source: .manualTest,
            in: context
        )
        try AppCaptureReconciler.markStaleOpenSessionsForReview(
            in: context,
            at: base.addingTimeInterval(3_000 + AppCaptureReconciler.maximumAutomaticDuration + 1)
        )

        try AppCaptureReconciler.recordEvent(
            template: tooShort,
            kind: .opened,
            at: base.addingTimeInterval(30_000),
            source: .manualTest,
            in: context
        )
        try AppCaptureReconciler.recordEvent(
            template: tooShort,
            kind: .closed,
            at: base.addingTimeInterval(30_030),
            source: .manualTest,
            in: context
        )

        let events = try context.fetch(FetchDescriptor<PersistedAppCaptureEvent>())
        let sessions = try context.fetch(FetchDescriptor<PersistedPendingAppSession>())

        guard events.count == 10, events.allSatisfy({ $0.processedAt != nil }) else {
            throw StoreSplitSelfTestError.appCaptureEventProcessing
        }

        let normalSessions = sessions.filter { $0.templateId == normal.id }
        guard normalSessions.count == 1,
              normalSessions[0].state == .ready,
              normalSessions[0].endAt == base.addingTimeInterval(600)
        else {
            throw StoreSplitSelfTestError.appCaptureDuplicatePairing
        }

        guard let switchedSession = sessions.first(where: { $0.templateId == switched.id }),
              switchedSession.state == .ready,
              switchedSession.closeReasonRawValue == AppCaptureCloseReason.switchedToAnotherTrackedApp.rawValue,
              switchedSession.endAt == base.addingTimeInterval(1_300),
              sessions.first(where: { $0.templateId == destination.id })?.state == .ready
        else {
            throw StoreSplitSelfTestError.appCaptureSwitchPairing
        }

        guard let missingStartSession = sessions.first(where: { $0.templateId == missingStart.id }),
              missingStartSession.state == .needsReview,
              missingStartSession.warning == .missingStart
        else {
            throw StoreSplitSelfTestError.appCaptureMissingStart
        }

        guard let missingStopSession = sessions.first(where: { $0.templateId == missingStop.id }),
              missingStopSession.state == .needsReview,
              missingStopSession.warning == .missingStop,
              missingStopSession.endAt == nil
        else {
            throw StoreSplitSelfTestError.appCaptureMissingStop
        }

        guard let tooShortSession = sessions.first(where: { $0.templateId == tooShort.id }),
              tooShortSession.state == .discarded,
              tooShortSession.warning == .belowMinimumDuration
        else {
            throw StoreSplitSelfTestError.appCaptureMinimumDuration
        }

        let resumable = PersistedAppCaptureTemplate(
            name: "Resume Grace",
            minimumDurationSeconds: 10
        )
        let briefInterruption = PersistedAppCaptureTemplate(
            name: "Brief Interruption",
            minimumDurationSeconds: 10
        )
        context.insert(resumable)
        context.insert(briefInterruption)
        try context.save()

        let resumeStart = base.addingTimeInterval(40_000)
        try AppCaptureReconciler.recordEvent(
            template: resumable,
            kind: .opened,
            at: resumeStart,
            source: .manualTest,
            in: context
        )
        try AppCaptureReconciler.recordEvent(
            template: briefInterruption,
            kind: .opened,
            at: resumeStart.addingTimeInterval(4),
            source: .manualTest,
            in: context
        )
        try AppCaptureReconciler.recordEvent(
            template: resumable,
            kind: .opened,
            at: resumeStart.addingTimeInterval(8),
            source: .manualTest,
            in: context
        )

        let resumedOpenSessions = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        ).filter { $0.templateId == resumable.id }
        let briefInterruptionSessions = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        ).filter { $0.templateId == briefInterruption.id }
        guard resumedOpenSessions.count == 1,
              resumedOpenSessions[0].state == .open,
              resumedOpenSessions[0].startAt == resumeStart,
              resumedOpenSessions[0].endAt == nil,
              briefInterruptionSessions.count == 1,
              briefInterruptionSessions[0].state == .discarded
        else {
            throw StoreSplitSelfTestError.appCaptureResumeGrace
        }

        let resumeEnd = resumeStart.addingTimeInterval(20)
        try AppCaptureReconciler.recordEvent(
            template: resumable,
            kind: .closed,
            at: resumeEnd,
            source: .manualTest,
            in: context
        )
        let resumedClosedSessions = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        ).filter { $0.templateId == resumable.id }
        guard resumedClosedSessions.count == 1,
              resumedClosedSessions[0].state == .ready,
              resumedClosedSessions[0].startAt == resumeStart,
              resumedClosedSessions[0].endAt == resumeEnd
        else {
            throw StoreSplitSelfTestError.appCaptureResumeGrace
        }

        let missingStartSessionID = missingStartSession.id
        let missingStartEventID = missingStartSession.endEventId
        let almostExpiredDate = missingStartSession.updatedAt
            .addingTimeInterval(AppCaptureReconciler.reviewRetentionDuration - 1)
        let earlyDeletionCount = try AppCaptureReconciler.purgeExpiredReviewSessions(
            in: context,
            at: almostExpiredDate
        )
        guard earlyDeletionCount == 0 else {
            throw StoreSplitSelfTestError.appCaptureReviewRetention
        }

        let deletionCount = try AppCaptureReconciler.purgeExpiredReviewSessions(
            in: context,
            at: missingStartSession.updatedAt
                .addingTimeInterval(AppCaptureReconciler.reviewRetentionDuration)
        )
        let remainingSessions = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        )
        let remainingEvents = try context.fetch(
            FetchDescriptor<PersistedAppCaptureEvent>()
        )
        guard deletionCount == 1,
              !remainingSessions.contains(where: { $0.id == missingStartSessionID }),
              missingStartEventID.map({ eventID in
                  !remainingEvents.contains(where: { $0.id == eventID })
              }) == true,
              remainingSessions.contains(where: { $0.id == missingStopSession.id })
        else {
            throw StoreSplitSelfTestError.appCaptureReviewRetention
        }

        let deviceLocked = PersistedAppCaptureTemplate(
            name: "Device Lock",
            minimumDurationSeconds: 60
        )
        context.insert(deviceLocked)
        let lockStart = base.addingTimeInterval(10_000)
        let lockEnd = lockStart.addingTimeInterval(120)
        try AppCaptureReconciler.recordEvent(
            template: deviceLocked,
            kind: .opened,
            at: lockStart,
            source: .manualTest,
            in: context
        )
        let deviceLockCloseCount = try AppCaptureReconciler.closeOpenSessionsForDeviceLock(
            in: context,
            at: lockEnd
        )
        let deviceLockSession = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        ).first { $0.templateId == deviceLocked.id }
        let deviceLockEvent = try context.fetch(
            FetchDescriptor<PersistedAppCaptureEvent>()
        ).first {
            $0.id == deviceLockSession?.endEventId
        }
        guard deviceLockCloseCount == 1,
              deviceLockSession?.state == .ready,
              deviceLockSession?.endAt == lockEnd,
              deviceLockSession?.closeReasonRawValue
                == AppCaptureCloseReason.deviceLocked.rawValue,
              deviceLockEvent?.sourceRawValue == AppCaptureEventSource.deviceLock.rawValue,
              deviceLockEvent?.processedAt == lockEnd
        else {
            throw StoreSplitSelfTestError.appCaptureDeviceLock
        }

        let recoveryGuard = PersistedAppCaptureTemplate(
            name: "Device Unlock Recovery Guard",
            minimumDurationSeconds: 10
        )
        context.insert(recoveryGuard)
        let recoveryStart = lockEnd.addingTimeInterval(60)
        try AppCaptureReconciler.recordEvent(
            template: recoveryGuard,
            kind: .opened,
            at: recoveryStart,
            source: .manualTest,
            in: context
        )
        guard try !AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(
            in: context
        ) else {
            throw StoreSplitSelfTestError.appCaptureDeviceLock
        }

        try AppCaptureReconciler.recordEvent(
            template: recoveryGuard,
            kind: .closed,
            at: recoveryStart.addingTimeInterval(30),
            source: .manualTest,
            in: context
        )
        guard try AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(
            in: context
        ) else {
            throw StoreSplitSelfTestError.appCaptureDeviceLock
        }

        #if os(iOS)
        var cleanupGate = AppCaptureLiveActivityCleanupGate()
        let cleanupGeneration = cleanupGate.begin()
        guard !cleanupGate.finish(UUID()),
              cleanupGate.finish(cleanupGeneration),
              !cleanupGate.finish(cleanupGeneration)
        else {
            throw StoreSplitSelfTestError.appCaptureDeviceLock
        }
        #endif
    }

    private static func runTimerSegmentSelfTest() throws {
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let timer = PersistedActiveTimer(
            modeRawValue: FocusTimerMode.stopwatch.rawValue,
            activeTimerMode: .focus,
            title: "Segment Test",
            startedAt: base,
            accumulatedPausedSeconds: 0,
            currentActiveSegmentStartedAt: base,
            stateRawValue: FocusTimerState.running.rawValue,
            createdAt: base,
            updatedAt: base
        )

        timer.togglePause(at: base.addingTimeInterval(10))
        timer.togglePause(at: base.addingTimeInterval(20))
        timer.togglePause(at: base.addingTimeInterval(30))
        timer.togglePause(at: base.addingTimeInterval(40))
        timer.complete(at: base.addingTimeInterval(50))

        let expected = [
            TimerActiveSegment(start: base, end: base.addingTimeInterval(10)),
            TimerActiveSegment(start: base.addingTimeInterval(20), end: base.addingTimeInterval(30)),
            TimerActiveSegment(start: base.addingTimeInterval(40), end: base.addingTimeInterval(50)),
        ]
        let totalDuration = timer.activeSegments.reduce(0) {
            $0 + $1.end.timeIntervalSince($1.start)
        }

        guard timer.activeSegments == expected,
              abs(totalDuration - 30) < 0.001
        else {
            throw StoreSplitSelfTestError.timerActiveSegments
        }
    }
    #endif
}

#if DEBUG
private enum StoreSplitSelfTestError: Error {
    case missingMigratedData
    case commandBridgeFreshContext
    case commandBridgeWriteVerification
    case detachedStoreRecovery
    case detachedStoreRecoveryIdempotence
    case detachedStoreVerification
    case preCloudBackup
    case categoryReconciliation
    case commandCategoryInterface
    case commandOccurrenceInterface
    case appCaptureEventProcessing
    case appCaptureDuplicatePairing
    case appCaptureSwitchPairing
    case appCaptureMissingStart
    case appCaptureMissingStop
    case appCaptureMinimumDuration
    case appCaptureResumeGrace
    case appCaptureReviewRetention
    case appCaptureConfirmation
    case appCaptureDeviceLock
    case timerActiveSegments
}
#endif

private enum DetachedStoreRecoveryError: Error {
    case verificationFailed
}

private struct SyncedStoreMergeReport {
    var insertedLifeCategories = 0
    var insertedPlans = 0
    var insertedActuals = 0
    var insertedDeadlineCategories = 0
    var insertedDeadlines = 0
    var insertedFocusItems = 0
    var insertedPersonalTasks = 0
    var insertedPersonalTaskProgressEntries = 0
    var insertedMemos = 0
    var insertedSharedFocusSessions = 0
    var insertedMatrices = 0
    var insertedMatrixPeriods = 0
    var insertedMatrixRows = 0
    var insertedMatrixItems = 0
    var insertedMatrixTransitions = 0

    var totalInserted: Int {
        insertedLifeCategories
            + insertedPlans
            + insertedActuals
            + insertedDeadlineCategories
            + insertedDeadlines
            + insertedFocusItems
            + insertedPersonalTasks
            + insertedPersonalTaskProgressEntries
            + insertedMemos
            + insertedSharedFocusSessions
            + insertedMatrices
            + insertedMatrixPeriods
            + insertedMatrixRows
            + insertedMatrixItems
            + insertedMatrixTransitions
    }
}

private struct ActiveTimerMigrationSnapshot: Codable {
    var idValue: String
    var modeRawValue: String
    var activeTimerModeRawValue: String
    var title: String
    var categoryName: String?
    var categorySymbolName: String?
    var categoryColorName: String?
    var countdownDurationSeconds: Double?
    var startedAt: Date?
    var pausedAt: Date?
    var completedAt: Date?
    var accumulatedPausedSeconds: Double
    var activeSegmentBoundaryValues: [Double]?
    var currentActiveSegmentStartedAt: Date?
    var stateRawValue: String
    var createdAt: Date
    var updatedAt: Date
    var linkedTaskKindRaw: String?
    var linkedTaskId: String?
    var linkedTaskTitleSnapshot: String?
    var linkedTaskCategoryNameSnapshot: String?
    var linkedTaskDateSnapshot: Date?
    var linkedDeadlineOccurrenceDueDate: Date?

    init(timer: PersistedActiveTimer) {
        idValue = timer.idValue
        modeRawValue = timer.modeRawValue
        activeTimerModeRawValue = timer.activeTimerModeRawValue
        title = timer.title
        categoryName = timer.categoryName
        categorySymbolName = timer.categorySymbolName
        categoryColorName = timer.categoryColorName
        countdownDurationSeconds = timer.countdownDurationSeconds
        startedAt = timer.startedAt
        pausedAt = timer.pausedAt
        completedAt = timer.completedAt
        accumulatedPausedSeconds = timer.accumulatedPausedSeconds
        activeSegmentBoundaryValues = timer.activeSegmentBoundaryValues
        currentActiveSegmentStartedAt = timer.currentActiveSegmentStartedAt
        stateRawValue = timer.stateRawValue
        createdAt = timer.createdAt
        updatedAt = timer.updatedAt
        linkedTaskKindRaw = timer.linkedTaskKindRaw
        linkedTaskId = timer.linkedTaskId
        linkedTaskTitleSnapshot = timer.linkedTaskTitleSnapshot
        linkedTaskCategoryNameSnapshot = timer.linkedTaskCategoryNameSnapshot
        linkedTaskDateSnapshot = timer.linkedTaskDateSnapshot
        linkedDeadlineOccurrenceDueDate = timer.linkedDeadlineOccurrenceDueDate
    }

    func makeTimer() -> PersistedActiveTimer {
        PersistedActiveTimer(
            idValue: idValue,
            modeRawValue: modeRawValue,
            activeTimerMode: ActiveTimerMode(rawValue: activeTimerModeRawValue) ?? .regular,
            title: title,
            categoryName: categoryName,
            categorySymbolName: categorySymbolName,
            categoryColorName: categoryColorName,
            countdownDurationSeconds: countdownDurationSeconds,
            startedAt: startedAt,
            pausedAt: pausedAt,
            completedAt: completedAt,
            accumulatedPausedSeconds: accumulatedPausedSeconds,
            activeSegmentBoundaryValues: activeSegmentBoundaryValues ?? [],
            currentActiveSegmentStartedAt: currentActiveSegmentStartedAt,
            stateRawValue: stateRawValue,
            createdAt: createdAt,
            updatedAt: updatedAt,
            linkedTaskKindRaw: linkedTaskKindRaw,
            linkedTaskId: linkedTaskId,
            linkedTaskTitleSnapshot: linkedTaskTitleSnapshot,
            linkedTaskCategoryNameSnapshot: linkedTaskCategoryNameSnapshot,
            linkedTaskDateSnapshot: linkedTaskDateSnapshot,
            linkedDeadlineOccurrenceDueDate: linkedDeadlineOccurrenceDueDate
        )
    }
}

#if os(macOS)
private struct MenuBarRunningTimerLabel: View {
    @Query(sort: \PersistedActiveTimer.updatedAt, order: .reverse)
    private var persistedTimers: [PersistedActiveTimer]
    @Query(sort: \PersistedSharedFocusSession.updatedAt, order: .reverse)
    private var sharedSessions: [PersistedSharedFocusSession]
    @State private var now = Date()

    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let shared = MenuBarTimerDisplay.activeSharedSession(in: sharedSessions) {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                    Text(MenuBarTimerDisplay.formattedTime(for: shared, at: now))
                        .monospacedDigit()
                }
            } else if let timer = MenuBarTimerDisplay.activeTimer(in: persistedTimers) {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                    Text(MenuBarTimerDisplay.formattedElapsed(for: timer, at: now))
                        .monospacedDigit()
                }
            } else {
                Image(systemName: "timer")
            }
        }
        .onReceive(tick) { date in
            now = date
        }
    }
}

private struct MenuBarRunningTimerMenu: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PersistedActiveTimer.updatedAt, order: .reverse)
    private var persistedTimers: [PersistedActiveTimer]
    @Query(sort: \PersistedSharedFocusSession.updatedAt, order: .reverse)
    private var sharedSessions: [PersistedSharedFocusSession]
    @State private var now = Date()

    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let shared = MenuBarTimerDisplay.activeSharedSession(in: sharedSessions) {
                Text(shared.title.isEmpty ? "Focus timer" : shared.title)
                Text(MenuBarTimerDisplay.formattedTime(for: shared, at: now))
                    .monospacedDigit()
                if shared.stateRawValue == SharedFocusSessionState.paused.rawValue {
                    Button("Resume") { SharedFocusCoordinator.transition(shared, action: .resume, in: modelContext) }
                } else {
                    Button("Pause") { SharedFocusCoordinator.transition(shared, action: .pause, in: modelContext) }
                }
                Button("Finish") { SharedFocusCoordinator.transition(shared, action: .finish, in: modelContext) }
                Divider()
                Button("Open DayTimeline") {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.windows.first?.makeKeyAndOrderFront(nil)
                }
            } else if let timer = MenuBarTimerDisplay.activeTimer(in: persistedTimers) {
                Text("\(timer.mode.title) timer running")
                Text("Elapsed: \(MenuBarTimerDisplay.formattedElapsed(for: timer, at: now))")
            } else {
                Text("No active timer")
            }
        }
        .onReceive(tick) { date in
            now = date
        }
    }

}

enum MenuBarTimerDisplay {
    static func activeSharedSession(in sessions: [PersistedSharedFocusSession]) -> PersistedSharedFocusSession? {
        let snapshot = SharedFocusSessionPolicy.activeSession(from: sessions.map(\.snapshot))
        return sessions.first { $0.idValue == snapshot?.id.uuidString }
    }

    static func formattedTime(for session: PersistedSharedFocusSession, at date: Date) -> String {
        if let remaining = SharedFocusSessionPolicy.remainingSeconds(for: session.snapshot, at: date) {
            return formatted(seconds: remaining)
        }
        return formatted(seconds: max(0, date.timeIntervalSince(session.startedAt) - session.accumulatedPausedSeconds))
    }

    static func activeTimer(in timers: [PersistedActiveTimer]) -> PersistedActiveTimer? {
        guard let timer = PersistedActiveTimer.activeTimer(in: timers),
              timer.focusState == .running || timer.focusState == .paused
        else { return nil }
        return timer
    }

    static func formattedElapsed(for timer: PersistedActiveTimer, at date: Date) -> String {
        formatted(seconds: timer.elapsedSeconds(at: date))
    }

    private static func formatted(seconds: TimeInterval) -> String {
        let elapsedSeconds = max(0, Int(seconds.rounded(.down)))
        let hours = elapsedSeconds / 3600
        let minutes = (elapsedSeconds % 3600) / 60
        let seconds = elapsedSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }
}
#endif
