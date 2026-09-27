import Foundation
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
        let snapshots = sharedSessions.map(\.snapshot)
        guard let shared = SharedFocusSessionPolicy.activeSession(from: snapshots),
              let record = sharedSessions.first(where: { $0.idValue == shared.id.uuidString }) else {
            for timer in localTimers where timer.sharedSessionID != nil && timer.focusState != .completed {
                if let sharedRecord = sharedSessions.first(where: {
                    $0.idValue == timer.sharedSessionID
                        && $0.stateRawValue == SharedFocusSessionState.completed.rawValue
                }) {
                    apply(sharedRecord.snapshot, to: timer)
                } else {
                    timer.complete(at: .now)
                }
            }
            save(context, operation: "finish local focus timer after shared completion")
            return
        }

        var didMutate = false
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
