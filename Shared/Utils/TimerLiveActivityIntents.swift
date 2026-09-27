#if os(iOS)
import AppIntents

struct ToggleTimerPauseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause or Resume Timer"

    @Parameter(title: "Timer ID")
    var timerID: String

    init() {}

    init(timerID: String) {
        self.timerID = timerID
    }

    func perform() async throws -> some IntentResult {
        #if LIVE_ACTIVITY_EXTENSION
        return .result()
        #else
        await TimerLiveActivityCommandCenter.togglePause(timerID: timerID)
        return .result()
        #endif
    }
}

struct FinishTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Finish Timer"
    static var openAppWhenRun = true

    @Parameter(title: "Timer ID")
    var timerID: String

    init() {}

    init(timerID: String) {
        self.timerID = timerID
    }

    func perform() async throws -> some IntentResult {
        #if LIVE_ACTIVITY_EXTENSION
        return .result()
        #else
        await TimerLiveActivityCommandCenter.finish(timerID: timerID)
        return .result()
        #endif
    }
}
#endif
