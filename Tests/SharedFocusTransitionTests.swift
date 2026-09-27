import Foundation

@main
enum SharedFocusTransitionTests {
    static func main() {
        let start = Date(timeIntervalSince1970: 1_000)
        let base = SharedFocusSessionSnapshot(
            id: UUID(), title: "Study", mode: .countdown,
            countdownDurationSeconds: 600, startedAt: start, pausedAt: nil,
            completedAt: nil, accumulatedPausedSeconds: 0,
            state: .running, originDeviceID: "phone", revision: 1,
            updatedAt: start
        )
        let paused = SharedFocusSessionPolicy.transition(base, action: .pause, at: start.addingTimeInterval(50))
        assert(paused.state == .paused && paused.pausedAt == start.addingTimeInterval(50) && paused.revision == 2)
        let resumed = SharedFocusSessionPolicy.transition(paused, action: .resume, at: start.addingTimeInterval(80))
        assert(resumed.state == .running && resumed.pausedAt == nil && resumed.accumulatedPausedSeconds == 30 && resumed.revision == 3)
        let finished = SharedFocusSessionPolicy.transition(resumed, action: .finish, at: start.addingTimeInterval(100))
        assert(finished.state == .completed && finished.completedAt == start.addingTimeInterval(100))
        assert(SharedFocusSessionPolicy.transition(finished, action: .resume, at: start.addingTimeInterval(110)) == finished)
    }
}
