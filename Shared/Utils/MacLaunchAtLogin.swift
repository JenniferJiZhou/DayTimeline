#if os(macOS)
import Foundation
import ServiceManagement
import SwiftData

enum MacLaunchAtLogin {
    static func registerIfPossible() {
        guard SMAppService.mainApp.status == .notRegistered else { return }
        try? SMAppService.mainApp.register()
    }
}

@MainActor
enum MacCommandInboxMonitor {
    private static var timer: Timer?
    /// Reloads the app's stores after the timer ran a command; set once the
    /// stores exist (DayTimelineApp.init). Commands save through their own
    /// context, so the stores do not see them otherwise.
    static var onCommandsProcessed: (@MainActor () -> Void)?

    static func start(modelContainer: ModelContainer) {
        guard timer == nil else { return }
        DayTimelineCommandInbox.processPending(in: modelContainer)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in
                if DayTimelineCommandInbox.processPending(in: modelContainer) {
                    MacCommandInboxMonitor.onCommandsProcessed?()
                }
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }
}
#endif
