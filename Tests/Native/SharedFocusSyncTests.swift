import CoreData
import Foundation
import SwiftData
@testable import DayTimeline

/// Two independent containers stand in for the Mac's registered objects and
/// newly received phone data. Only the cloud delivery boundary is simulated;
/// publishing, finishing, persistence and local timer reconciliation are real.
@main
enum SharedFocusSyncTests {
    @MainActor
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedFocusSyncTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let schema = Schema([PersistedSharedFocusSession.self, PersistedActiveTimer.self])
        let sharedConfiguration = ModelConfiguration(
            "Shared", schema: Schema([PersistedSharedFocusSession.self]),
            url: directory.appendingPathComponent("shared.store"), cloudKitDatabase: .none
        )
        func localConfiguration(_ device: String) -> ModelConfiguration {
            ModelConfiguration(
                "Local", schema: Schema([PersistedActiveTimer.self]),
                url: directory.appendingPathComponent("\(device).store"), cloudKitDatabase: .none
            )
        }
        let mac = try ModelContainer(for: schema, configurations: [sharedConfiguration, localConfiguration("mac")])
        let macContext = mac.mainContext
        macContext.autosaveEnabled = false
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let finish = start.addingTimeInterval(120)
        let macTimer = PersistedActiveTimer(
            modeRawValue: FocusTimerMode.stopwatch.rawValue,
            activeTimerMode: .focus, title: "Shared sync test", startedAt: start,
            currentActiveSegmentStartedAt: start, stateRawValue: FocusTimerState.running.rawValue
        )
        macContext.insert(macTimer)
        precondition(SharedFocusCoordinator.publishStart(macTimer, in: macContext))
        precondition(MenuBarTimerDisplay.activeTimer(in: [macTimer])?.idValue == macTimer.idValue,
                     "The menu bar must still show a running local timer")
        let macShared = try macContext.fetch(FetchDescriptor<PersistedSharedFocusSession>())

        let phone = try ModelContainer(for: schema, configurations: [sharedConfiguration, localConfiguration("phone")])
        let phoneContext = phone.mainContext
        phoneContext.autosaveEnabled = false
        let phoneShared = try phoneContext.fetch(FetchDescriptor<PersistedSharedFocusSession>())
        SharedFocusCoordinator.reconcile(phoneShared, localTimers: [], in: phoneContext)
        let phoneTimers = try phoneContext.fetch(FetchDescriptor<PersistedActiveTimer>())
        let phoneTimer = phoneTimers.first { $0.sharedSessionID == macTimer.sharedSessionID }!
        precondition(phoneTimer.focusState == .running, "Mac start reaches the phone")
        precondition(SharedFocusCoordinator.transition(phoneTimer, action: .finish, at: finish, in: phoneContext))
        precondition(phoneShared.first?.stateRawValue == SharedFocusSessionState.completed.rawValue)

        // A CloudKit event can arrive before the view's @Query refreshes its
        // already registered object. Passing that stale array must still stop
        // the Mac's existing timer, without requiring the timer screen to open.
        SharedFocusCoordinator.reconcile(macShared, localTimers: [macTimer], in: macContext)
        precondition(macTimer.focusState == .completed, "Phone finish must stop the Mac's registered timer after import")
        precondition(macTimer.completedAt == finish, "Use the phone's finish time, not the later receipt time")
        precondition(macTimer.sharedRevision == 2)
        precondition(MenuBarTimerDisplay.activeTimer(in: [macTimer]) == nil,
                     "A completed shared timer must not remain in the menu bar's running-timer fallback")
        SharedFocusCoordinator.reconcile(macShared, localTimers: [macTimer], in: macContext)
        precondition(macTimer.completedAt == finish, "Repeated delivery must not move the finish time")
        print("PASS: Mac start -> phone finish -> Mac stops, stale query and duplicate delivery")

        // Model delivery must work without creating a SwiftUI view or manually
        // asking the coordinator to refresh after each notification.
        let center = NotificationCenter()
        let monitor = SharedFocusSyncMonitor(container: mac, notificationCenter: center)
        let nextStart = start.addingTimeInterval(600)
        let nextFinish = nextStart.addingTimeInterval(90)
        let phoneStart = PersistedActiveTimer(
            modeRawValue: FocusTimerMode.stopwatch.rawValue,
            activeTimerMode: .focus, title: "Phone start", startedAt: nextStart,
            currentActiveSegmentStartedAt: nextStart,
            stateRawValue: FocusTimerState.running.rawValue
        )
        phoneContext.insert(phoneStart)
        precondition(SharedFocusCoordinator.publishStart(phoneStart, in: phoneContext))
        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        let receivedTimer = try macContext.fetch(FetchDescriptor<PersistedActiveTimer>())
            .first { $0.sharedSessionID == phoneStart.sharedSessionID }!
        precondition(receivedTimer.focusState == .running, "Delivered start creates a local mirror without a view")
        precondition(SharedFocusCoordinator.transition(phoneStart, action: .finish, at: nextFinish, in: phoneContext))
        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        precondition(receivedTimer.focusState == .completed, "Delivered finish stops the mirror without a view")
        precondition(receivedTimer.completedAt == nextFinish)
        let count = try macContext.fetchCount(FetchDescriptor<PersistedActiveTimer>())
        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        let duplicateCount = try macContext.fetchCount(FetchDescriptor<PersistedActiveTimer>())
        precondition(duplicateCount == count,
                     "Duplicate imports must not create extra local timers")
        withExtendedLifetime(monitor) {}
        print("PASS: App-level delivery applies remote start and finish with no timer UI")

        // The Mac command bridge and menu bar can save while the main window
        // is inactive. Exercise the real SwiftData didSave notification too.
        let appMonitor = SharedFocusSyncMonitor(container: mac)
        let writer = ModelContext(mac)
        writer.autosaveEnabled = false
        let commandStart = nextStart.addingTimeInterval(600)
        let commandID = UUID()
        let command = PersistedSharedFocusSession(snapshot: SharedFocusSessionSnapshot(
            id: commandID, title: "Command focus", mode: .openEnded,
            countdownDurationSeconds: nil, startedAt: commandStart,
            pausedAt: nil, completedAt: nil, accumulatedPausedSeconds: 0,
            state: .running, originDeviceID: "test-mac", revision: 1, updatedAt: commandStart
        ))
        writer.insert(command)
        try writer.save()
        var commandTimer: PersistedActiveTimer?
        for _ in 0..<100 {
            commandTimer = try macContext.fetch(FetchDescriptor<PersistedActiveTimer>())
                .first { $0.sharedSessionID == commandID.uuidString }
            if commandTimer != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(commandTimer?.focusState == .running, "A command-context save starts the local mirror without a view")
        let commandFinish = commandStart.addingTimeInterval(60)
        command.apply(SharedFocusSessionPolicy.transition(command.snapshot, action: .finish, at: commandFinish))
        try writer.save()
        for _ in 0..<100 {
            if commandTimer?.focusState == .completed { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(commandTimer?.focusState == .completed, "A command-context finish stops the local mirror without a view")
        precondition(commandTimer?.completedAt == commandFinish)
        withExtendedLifetime(appMonitor) {}
        print("PASS: Real SwiftData didSave applies command-context start and finish")
    }
}
