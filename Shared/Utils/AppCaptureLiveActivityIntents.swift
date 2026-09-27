#if os(iOS)
import AppIntents

struct FinishAppCaptureIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Finish App Capture"
    static var openAppWhenRun = true

    @Parameter(title: "Template ID")
    var templateID: String

    init() {}

    init(templateID: String) {
        self.templateID = templateID
    }

    func perform() async throws -> some IntentResult {
        #if LIVE_ACTIVITY_EXTENSION
        return .result()
        #else
        try await AppCaptureIntentCommandCenter.finish(templateID: templateID)
        return .result()
        #endif
    }
}
#endif
