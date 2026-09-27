import Foundation

enum SharedFocusSessionState: String, Codable, Sendable {
    case running
    case paused
    case completed
}

enum SharedFocusSessionMode: String, Codable, Sendable {
    case countdown
    case openEnded
}

enum SharedFocusSessionAction: String, Codable, Sendable {
    case pause
    case resume
    case finish
}

struct SharedFocusSessionSnapshot: Codable, Equatable, Sendable {
    var id: UUID
    var title: String
    var mode: SharedFocusSessionMode
    var countdownDurationSeconds: TimeInterval?
    var startedAt: Date
    var pausedAt: Date?
    var completedAt: Date?
    var accumulatedPausedSeconds: TimeInterval
    var state: SharedFocusSessionState
    var originDeviceID: String
    var revision: Int
    var updatedAt: Date
}

enum SharedFocusSessionPolicy {
    static func transition(
        _ session: SharedFocusSessionSnapshot,
        action: SharedFocusSessionAction,
        at date: Date
    ) -> SharedFocusSessionSnapshot {
        guard session.state != .completed else { return session }
        var result = session
        switch action {
        case .pause:
            guard session.state == .running else { return session }
            result.state = .paused
            result.pausedAt = date
        case .resume:
            guard session.state == .paused else { return session }
            result.accumulatedPausedSeconds += max(0, date.timeIntervalSince(session.pausedAt ?? date))
            result.state = .running
            result.pausedAt = nil
        case .finish:
            result.state = .completed
            result.completedAt = date
        }
        result.revision += 1
        result.updatedAt = date
        return result
    }

    static func remainingSeconds(
        for session: SharedFocusSessionSnapshot,
        at date: Date
    ) -> TimeInterval? {
        guard let duration = session.countdownDurationSeconds else { return nil }
        let reference = session.pausedAt ?? session.completedAt ?? date
        let elapsed = max(0, reference.timeIntervalSince(session.startedAt) - session.accumulatedPausedSeconds)
        return max(0, duration - elapsed)
    }

    static func resolve(
        local: SharedFocusSessionSnapshot,
        incoming: SharedFocusSessionSnapshot
    ) -> SharedFocusSessionSnapshot {
        guard local.id == incoming.id else {
            return incoming.updatedAt > local.updatedAt ? incoming : local
        }
        if local.state == .completed, incoming.state != .completed { return local }
        if incoming.state == .completed, local.state != .completed { return incoming }
        if incoming.revision != local.revision {
            return incoming.revision > local.revision ? incoming : local
        }
        return incoming.updatedAt > local.updatedAt ? incoming : local
    }

    static func activeSession(
        from sessions: [SharedFocusSessionSnapshot]
    ) -> SharedFocusSessionSnapshot? {
        sessions
            .filter { $0.state != .completed }
            .max { lhs, rhs in
                if lhs.updatedAt == rhs.updatedAt { return lhs.revision < rhs.revision }
                return lhs.updatedAt < rhs.updatedAt
            }
    }

    static func activeSessionIDs(
        in sessions: [SharedFocusSessionSnapshot]
    ) -> Set<UUID> {
        Set(sessions.lazy.filter { $0.state != .completed }.map(\.id))
    }

    static func shouldCreateLocalMirror(
        for session: SharedFocusSessionSnapshot,
        existingLocalSessionIDs: Set<UUID>
    ) -> Bool {
        session.state != .completed && !existingLocalSessionIDs.contains(session.id)
    }

    static func completionDate(for session: SharedFocusSessionSnapshot) -> Date {
        session.completedAt ?? session.updatedAt
    }
}
