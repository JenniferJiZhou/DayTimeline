#if os(iOS)
import ActivityKit
import Foundation

struct TimerActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var timerState: String
        var displayStartDate: Date?
        var displayEndDate: Date?
        var frozenSeconds: Double

        var isPaused: Bool {
            timerState == "paused"
        }
    }

    var timerID: String
    var title: String
    var symbolName: String
    var timerMode: String
    var accentColorName: String?

    var isCountdown: Bool {
        timerMode == "countdown"
    }
}
#endif
