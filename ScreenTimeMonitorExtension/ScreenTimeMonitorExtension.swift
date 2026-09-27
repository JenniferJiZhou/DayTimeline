import DeviceActivity
import Foundation
import UserNotifications

final class ScreenTimeMonitorExtension: DeviceActivityMonitor {
    override func eventDidReachThreshold(
        _ event: DeviceActivityEvent.Name,
        activity: DeviceActivityName
    ) {
        super.eventDidReachThreshold(event, activity: activity)

        switch (activity, event) {
        case (.dayTimelineContinuousUseSeed, .dayTimelineContinuousUseSeedReached):
            beginSessionWindow()
        case (.dayTimelineContinuousUseSession, .dayTimelineContinuousUseTargetReached):
            deliverReminderOnce()
        default:
            break
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)

        switch activity {
        case .dayTimelineContinuousUseSeed:
            rearmSeed()
        case .dayTimelineContinuousUseSession:
            ScreenTimeContinuousUsePreferences.notifiedSessionIdentifier = nil
            rearmSeed()
        default:
            break
        }
    }

    private func beginSessionWindow() {
        ScreenTimeContinuousUsePreferences.notifiedSessionIdentifier = nil
        do {
            try ScreenTimeContinuousUseMonitorController.armSession()
        } catch {
            rearmSeed()
        }
    }

    private func rearmSeed() {
        guard ScreenTimeContinuousUsePreferences.isEnabled else {
            ScreenTimeContinuousUseMonitorController.stop()
            return
        }

        do {
            try ScreenTimeContinuousUseMonitorController.armSeed()
        } catch {
            ScreenTimeContinuousUseMonitorController.stop()
        }
    }

    private func deliverReminderOnce() {
        guard ScreenTimeContinuousUsePreferences.isEnabled,
              ScreenTimeContinuousUsePreferences.notifiedSessionIdentifier == nil
        else {
            return
        }

        let sessionIdentifier = UUID().uuidString
        ScreenTimeContinuousUsePreferences.notifiedSessionIdentifier = sessionIdentifier

        let configuration = ScreenTimeContinuousUsePreferences.configuration
        let content = UNMutableNotificationContent()
        content.title = "Take a short break?"
        content.body = "You've used your selected apps for about \(configuration.targetMinutes) minutes in the last \(configuration.totalWindowMinutes) minutes."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "continuous-use-reminder.\(sessionIdentifier)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
