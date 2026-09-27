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

    static func start(modelContainer: ModelContainer) {
        guard timer == nil else { return }
        DayTimelineCommandInbox.processPending(in: modelContainer)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in
                DayTimelineCommandInbox.processPending(in: modelContainer)
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }
}
#endif
