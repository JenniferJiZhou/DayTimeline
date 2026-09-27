import Foundation

@main
enum SharedFocusSessionPolicyTests {
    static func main() {
        let start = Date(timeIntervalSince1970: 1_000)
        let running = SharedFocusSessionSnapshot(
            id: UUID(), title: "Study", mode: .countdown,
            countdownDurationSeconds: 600, startedAt: start, pausedAt: nil,
            completedAt: nil, accumulatedPausedSeconds: 30,
            state: .running, originDeviceID: "phone", revision: 2,
            updatedAt: start.addingTimeInterval(30)
        )
        assert(SharedFocusSessionPolicy.remainingSeconds(for: running, at: start.addingTimeInterval(130)) == 500)

        var paused = running
        paused.state = .paused
        paused.pausedAt = start.addingTimeInterval(100)
        assert(SharedFocusSessionPolicy.remainingSeconds(for: paused, at: start.addingTimeInterval(500)) == 530)

        var newer = paused
        newer.revision = 3
        newer.updatedAt = start.addingTimeInterval(101)
        assert(SharedFocusSessionPolicy.resolve(local: running, incoming: newer) == newer)
        assert(SharedFocusSessionPolicy.resolve(local: newer, incoming: running) == newer)

        var finished = newer
        finished.state = .completed
        finished.revision = 4
        finished.completedAt = start.addingTimeInterval(120)
        assert(SharedFocusSessionPolicy.resolve(local: finished, incoming: newer) == finished)
        assert(
            SharedFocusSessionPolicy.completionDate(for: finished)
                == start.addingTimeInterval(120)
        )

        let second = SharedFocusSessionSnapshot(
            id: UUID(), title: "Other", mode: .openEnded,
            countdownDurationSeconds: nil, startedAt: start, pausedAt: nil,
            completedAt: nil, accumulatedPausedSeconds: 0,
            state: .running, originDeviceID: "mac", revision: 1,
            updatedAt: start.addingTimeInterval(200)
        )
        assert(SharedFocusSessionPolicy.activeSession(from: [finished, running, second])?.id == second.id)

        assert(
            SharedFocusSessionPolicy.shouldCreateLocalMirror(
                for: second,
                existingLocalSessionIDs: []
            )
        )
        assert(
            !SharedFocusSessionPolicy.shouldCreateLocalMirror(
                for: second,
                existingLocalSessionIDs: [second.id]
            )
        )
        assert(
            !SharedFocusSessionPolicy.shouldCreateLocalMirror(
                for: finished,
                existingLocalSessionIDs: []
            )
        )

        let activeIDs = SharedFocusSessionPolicy.activeSessionIDs(in: [finished, running, second])
        assert(activeIDs == Set([running.id, second.id]))
    }
}
