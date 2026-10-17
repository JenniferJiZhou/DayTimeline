import CoreData
import Foundation
import OSLog
import SwiftData

@MainActor
enum SharedFocusCoordinator {
    private static let deviceKey = "dayTimeline.sharedFocus.deviceID"

    static var deviceID: String {
        if let value = UserDefaults.standard.string(forKey: deviceKey) { return value }
        let value = UUID().uuidString
        UserDefaults.standard.set(value, forKey: deviceKey)
        return value
    }

    @discardableResult
    static func publishStart(_ timer: PersistedActiveTimer, in context: ModelContext) -> Bool {
        let now = timer.startedAt ?? .now
        let id = UUID(uuidString: timer.idValue) ?? UUID()
        let snapshot = SharedFocusSessionSnapshot(
            id: id, title: timer.title,
            mode: timer.focusMode == .countdown ? .countdown : .openEnded,
            countdownDurationSeconds: timer.countdownDurationSeconds,
            startedAt: now, pausedAt: nil, completedAt: nil,
            accumulatedPausedSeconds: 0, state: .running,
            originDeviceID: deviceID, revision: 1, updatedAt: now
        )
        for shared in fetch(in: context) where shared.stateRawValue != SharedFocusSessionState.completed.rawValue {
            shared.apply(SharedFocusSessionPolicy.transition(shared.snapshot, action: .finish, at: now))
        }
        timer.sharedSessionID = id.uuidString
        timer.sharedRevision = 1
        timer.sharedOriginDeviceID = deviceID
        context.insert(PersistedSharedFocusSession(snapshot: snapshot))
        return save(context, operation: "start shared focus timer")
    }

    @discardableResult
    static func transition(
        _ timer: PersistedActiveTimer,
        action: SharedFocusSessionAction,
        at date: Date = .now,
        in context: ModelContext
    ) -> Bool {
        switch action {
        case .pause:
            guard timer.focusState == .running else { return true }
            timer.togglePause(at: date)
        case .resume:
            guard timer.focusState == .paused else { return true }
            timer.togglePause(at: date)
        case .finish:
            timer.complete(at: date)
        }

        let sharedSessions = fetch(in: context)
        if action == .finish {
            for shared in sharedSessions
            where shared.stateRawValue != SharedFocusSessionState.completed.rawValue {
                let updated = SharedFocusSessionPolicy.transition(
                    shared.snapshot,
                    action: .finish,
                    at: date
                )
                shared.apply(updated)
                if shared.idValue == timer.sharedSessionID {
                    timer.sharedRevision = updated.revision
                }
            }
        } else if let id = timer.sharedSessionID,
                  let shared = sharedSessions.first(where: { $0.idValue == id }) {
            let updated = SharedFocusSessionPolicy.transition(
                shared.snapshot,
                action: action,
                at: date
            )
            shared.apply(updated)
            timer.sharedRevision = updated.revision
        }

        return save(context, operation: "update shared focus timer")
    }

    @discardableResult
    static func transition(
        _ shared: PersistedSharedFocusSession,
        action: SharedFocusSessionAction,
        in context: ModelContext
    ) -> Bool {
        let now = Date.now
        if action == .finish {
            for active in fetch(in: context)
            where active.stateRawValue != SharedFocusSessionState.completed.rawValue {
                active.apply(
                    SharedFocusSessionPolicy.transition(active.snapshot, action: .finish, at: now)
                )
            }
        } else {
            shared.apply(SharedFocusSessionPolicy.transition(shared.snapshot, action: action, at: now))
        }
        return save(context, operation: "update shared focus timer")
    }

    static func reconcile(_ sharedSessions: [PersistedSharedFocusSession], localTimers: [PersistedActiveTimer], in context: ModelContext) {
        // A cloud import (or a command saved by another context) can precede
        // @Query refreshing its registered objects. Read through a fresh context
        // before deciding whether the local timer should keep running.
        let refreshed = refreshSharedSessions(in: context)
        let sharedSessions = refreshed?.sessions ?? sharedSessions
        let snapshots = sharedSessions.map(\.snapshot)
        guard let shared = SharedFocusSessionPolicy.activeSession(from: snapshots),
              let record = sharedSessions.first(where: { $0.idValue == shared.id.uuidString }) else {
            var didMutate = refreshed?.didMergeChanges ?? false
            for timer in localTimers where timer.sharedSessionID != nil && timer.focusState != .completed {
                if let sharedRecord = sharedSessions.first(where: {
                    $0.idValue == timer.sharedSessionID
                        && $0.stateRawValue == SharedFocusSessionState.completed.rawValue
                }) {
                    apply(sharedRecord.snapshot, to: timer)
                } else {
                    timer.complete(at: .now)
                }
                didMutate = true
            }
            if didMutate {
                save(context, operation: "finish local focus timer after shared completion")
            }
            return
        }

        var didMutate = refreshed?.didMergeChanges ?? false
        let now = Date.now
        for staleShared in sharedSessions
        where staleShared.idValue != record.idValue
            && staleShared.stateRawValue != SharedFocusSessionState.completed.rawValue {
            staleShared.apply(
                SharedFocusSessionPolicy.transition(staleShared.snapshot, action: .finish, at: now)
            )
            didMutate = true
        }
        for staleTimer in localTimers
        where staleTimer.sharedSessionID != nil
            && staleTimer.sharedSessionID != record.idValue
            && staleTimer.focusState != .completed {
            staleTimer.complete(at: now)
            didMutate = true
        }

        if let timer = localTimers.first(where: { $0.sharedSessionID == record.idValue }) {
            if record.revision > timer.sharedRevision {
                apply(record.snapshot, to: timer)
                didMutate = true
            }
            if didMutate {
                save(context, operation: "reconcile shared focus timer")
            }
            return
        }

        let existingLocalSessionIDs = Set(
            localTimers.compactMap { timer in
                timer.sharedSessionID.flatMap(UUID.init(uuidString:))
            }
        )
        if SharedFocusSessionPolicy.shouldCreateLocalMirror(
            for: record.snapshot,
            existingLocalSessionIDs: existingLocalSessionIDs
        ) {
            createLocalMirror(from: record.snapshot, in: context)
            didMutate = true
        }
        if didMutate {
            save(context, operation: "create local shared focus mirror")
        }
    }

    private static func refreshSharedSessions(
        in context: ModelContext
    ) -> (sessions: [PersistedSharedFocusSession], didMergeChanges: Bool)? {
        do {
            let reader = ModelContext(context.container)
            reader.autosaveEnabled = false
            let incoming = try reader.fetch(FetchDescriptor<PersistedSharedFocusSession>()).map(\.snapshot)
            let sessions = try context.fetch(FetchDescriptor<PersistedSharedFocusSession>())
            let incomingByID = Dictionary(incoming.map { ($0.id.uuidString, $0) }, uniquingKeysWith: {
                SharedFocusSessionPolicy.resolve(local: $0, incoming: $1)
            })
            var didMergeChanges = false
            for session in sessions {
                guard let snapshot = incomingByID[session.idValue] else { continue }
                let local = session.snapshot
                let resolved = SharedFocusSessionPolicy.resolve(local: local, incoming: snapshot)
                if resolved != local {
                    session.apply(resolved)
                    didMergeChanges = true
                }
            }
            return (sessions, didMergeChanges)
        } catch {
            Logger(subsystem: "com.JenniferJi.DayTimeline", category: "SharedFocus")
                .error("Unable to refresh shared focus: \(String(describing: error), privacy: .private)")
            return nil
        }
    }

    private static func apply(_ shared: SharedFocusSessionSnapshot, to timer: PersistedActiveTimer) {
        switch (timer.focusState, shared.state) {
        case (.running, .paused): timer.togglePause(at: shared.pausedAt ?? shared.updatedAt)
        case (.paused, .running): timer.togglePause(at: shared.updatedAt)
        case (_, .completed):
            timer.complete(
                at: SharedFocusSessionPolicy.completionDate(for: shared)
            )
        default: break
        }
        timer.accumulatedPausedSeconds = shared.accumulatedPausedSeconds
        timer.sharedRevision = shared.revision
        timer.updatedAt = shared.updatedAt
    }

    private static func createLocalMirror(from shared: SharedFocusSessionSnapshot, in context: ModelContext) {
        let timer = PersistedActiveTimer(
            idValue: shared.id.uuidString,
            modeRawValue: shared.mode == .countdown ? FocusTimerMode.countdown.rawValue : FocusTimerMode.stopwatch.rawValue,
            activeTimerMode: .focus, title: shared.title,
            countdownDurationSeconds: shared.countdownDurationSeconds,
            startedAt: shared.startedAt, pausedAt: shared.pausedAt,
            completedAt: shared.completedAt,
            accumulatedPausedSeconds: shared.accumulatedPausedSeconds,
            currentActiveSegmentStartedAt: shared.state == .running ? shared.updatedAt : nil,
            stateRawValue: shared.state == .running ? FocusTimerState.running.rawValue : FocusTimerState.paused.rawValue,
            createdAt: shared.startedAt, updatedAt: shared.updatedAt,
            sharedSessionID: shared.id.uuidString, sharedRevision: shared.revision,
            sharedOriginDeviceID: shared.originDeviceID
        )
        context.insert(timer)
    }

    private static func publishSharedState(
        for timer: PersistedActiveTimer,
        action: SharedFocusSessionAction,
        in context: ModelContext
    ) -> Bool {
        let sharedSessions = fetch(in: context)
        if action == .finish {
            for shared in sharedSessions
            where shared.stateRawValue != SharedFocusSessionState.completed.rawValue {
                let updated = SharedFocusSessionPolicy.transition(
                    shared.snapshot,
                    action: .finish,
                    at: timer.updatedAt
                )
                shared.apply(updated)
                if shared.idValue == timer.sharedSessionID {
                    timer.sharedRevision = updated.revision
                }
            }
        } else if let id = timer.sharedSessionID,
                  let shared = sharedSessions.first(where: { $0.idValue == id }) {
            let updated = SharedFocusSessionPolicy.transition(
                shared.snapshot,
                action: action,
                at: timer.updatedAt
            )
            shared.apply(updated)
            timer.sharedRevision = updated.revision
        }
        return save(context, operation: "publish shared focus state")
    }

    @discardableResult
    private static func save(_ context: ModelContext, operation: String) -> Bool {
        do {
            try context.save()
            return true
        } catch {
            assertionFailure("Unable to \(operation): \(error)")
            return false
        }
    }

    private static func fetch(in context: ModelContext) -> [PersistedSharedFocusSession] {
        (try? context.fetch(FetchDescriptor<PersistedSharedFocusSession>())) ?? []
    }
}

/// Applies delivered focus changes even when no timer screen is rendering.
/// CloudKit delivery remains asynchronous; this observes completed delivery,
/// rather than trying to force or repeatedly poll the mirroring engine.
@MainActor
final class SharedFocusSyncMonitor {
    private let container: ModelContainer
    private let notificationCenter: NotificationCenter
    private var observers: [NSObjectProtocol] = []
    private var isReconciling = false

    init(container: ModelContainer, notificationCenter: NotificationCenter = .default) {
        self.container = container
        self.notificationCenter = notificationCenter
        observers.append(notificationCenter.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        observers.append(notificationCenter.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil, event.succeeded
            else { return }
            MainActor.assumeIsolated { self?.refresh() }
        })
        observers.append(notificationCenter.addObserver(
            forName: ModelContext.didSave, object: nil, queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self,
                      let context = notification.object as? ModelContext,
                      context.container === self.container
                else { return }
                let changedIDs = [ModelContext.NotificationKey.insertedIdentifiers,
                                  .updatedIdentifiers, .deletedIdentifiers].flatMap {
                    notification.userInfo?[$0.rawValue] as? [PersistentIdentifier] ?? []
                }
                guard changedIDs.contains(where: { $0.entityName == "PersistedSharedFocusSession" }) else { return }
                // A didSave callback may still be unwinding its save. Apply
                // local mirrors on the next actor turn, outside that callback.
                Task { @MainActor [weak self] in self?.refresh() }
            }
        })
        refresh()
    }

    deinit {
        for observer in observers { notificationCenter.removeObserver(observer) }
    }

    func refresh() {
        guard !isReconciling else { return }
        isReconciling = true
        defer { isReconciling = false }
        do {
            let context = container.mainContext
            let sessions = try context.fetch(FetchDescriptor<PersistedSharedFocusSession>())
            let timers = try context.fetch(FetchDescriptor<PersistedActiveTimer>())
            SharedFocusCoordinator.reconcile(sessions, localTimers: timers, in: context)
        } catch {
            Logger(subsystem: "com.JenniferJi.DayTimeline", category: "SharedFocus")
                .error("Unable to apply shared focus delivery: \(String(describing: error), privacy: .private)")
        }
    }
}
