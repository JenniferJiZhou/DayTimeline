import Foundation

#if os(iOS)
import DeviceActivity
import FamilyControls
import ManagedSettings

extension DeviceActivityName {
    static let dayTimelineContinuousUseSeed = Self("DayTimeline.ContinuousUse.Seed")
    static let dayTimelineContinuousUseSession = Self("DayTimeline.ContinuousUse.Session")
}

extension DeviceActivityEvent.Name {
    static let dayTimelineContinuousUseSeedReached = Self("DayTimeline.ContinuousUse.SeedReached")
    static let dayTimelineContinuousUseTargetReached = Self("DayTimeline.ContinuousUse.TargetReached")
}

enum ScreenTimeContinuousUsePreferences {
    static let appGroupIdentifier = "group.com.JenniferJi.DayTimeline"
    static let enabledKey = "dayTimeline.continuousUse.enabled"
    static let targetMinutesKey = "dayTimeline.continuousUse.targetMinutes"
    static let graceMinutesKey = "dayTimeline.continuousUse.graceMinutes"
    static let selectionKey = "dayTimeline.continuousUse.selection"
    static let notifiedSessionKey = "dayTimeline.continuousUse.notifiedSession"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }

    static var isEnabled: Bool {
        get { defaults?.bool(forKey: enabledKey) ?? false }
        set { defaults?.set(newValue, forKey: enabledKey) }
    }

    static var configuration: ScreenTimeContinuousUseConfiguration {
        let storedTarget = defaults?.object(forKey: targetMinutesKey) as? Int
        let storedGrace = defaults?.object(forKey: graceMinutesKey) as? Int
        return ScreenTimeContinuousUsePolicy.normalized(
            targetMinutes: storedTarget ?? ScreenTimeContinuousUsePolicy.defaultTargetMinutes,
            graceMinutes: storedGrace ?? ScreenTimeContinuousUsePolicy.defaultGraceMinutes
        )
    }

    static var targetMinutes: Int {
        get { configuration.targetMinutes }
        set {
            let value = ScreenTimeContinuousUsePolicy.normalized(
                targetMinutes: newValue,
                graceMinutes: graceMinutes
            ).targetMinutes
            defaults?.set(value, forKey: targetMinutesKey)
        }
    }

    static var graceMinutes: Int {
        get { configuration.graceMinutes }
        set {
            let value = ScreenTimeContinuousUsePolicy.normalized(
                targetMinutes: targetMinutes,
                graceMinutes: newValue
            ).graceMinutes
            defaults?.set(value, forKey: graceMinutesKey)
        }
    }

    static var selection: FamilyActivitySelection {
        get {
            guard let data = defaults?.data(forKey: selectionKey),
                  let selection = try? PropertyListDecoder().decode(
                    FamilyActivitySelection.self,
                    from: data
                  )
            else {
                return FamilyActivitySelection()
            }
            return selection
        }
        set {
            guard let data = try? PropertyListEncoder().encode(newValue) else {
                defaults?.removeObject(forKey: selectionKey)
                return
            }
            defaults?.set(data, forKey: selectionKey)
        }
    }

    static var notifiedSessionIdentifier: String? {
        get { defaults?.string(forKey: notifiedSessionKey) }
        set {
            if let newValue {
                defaults?.set(newValue, forKey: notifiedSessionKey)
            } else {
                defaults?.removeObject(forKey: notifiedSessionKey)
            }
        }
    }

    static func reset() {
        defaults?.removeObject(forKey: enabledKey)
        defaults?.removeObject(forKey: targetMinutesKey)
        defaults?.removeObject(forKey: graceMinutesKey)
        defaults?.removeObject(forKey: selectionKey)
        defaults?.removeObject(forKey: notifiedSessionKey)
    }
}

enum ScreenTimeContinuousUseMonitorController {
    private static let center = DeviceActivityCenter()

    static func stop() {
        center.stopMonitoring([
            .dayTimelineContinuousUseSeed,
            .dayTimelineContinuousUseSession,
        ])
    }

    static func armSeed(now: Date = Date()) throws {
        center.stopMonitoring([.dayTimelineContinuousUseSeed])

        let selection = ScreenTimeContinuousUsePreferences.selection
        guard ScreenTimeContinuousUsePreferences.isEnabled,
              !selection.applicationTokens.isEmpty
        else {
            return
        }

        let event = usageEvent(
            applications: selection.applicationTokens,
            thresholdMinutes: 1
        )
        try center.startMonitoring(
            .dayTimelineContinuousUseSeed,
            during: oneShotSchedule(startingAt: now, durationMinutes: 24 * 60),
            events: [.dayTimelineContinuousUseSeedReached: event]
        )
    }

    static func armSession(now: Date = Date()) throws {
        center.stopMonitoring([.dayTimelineContinuousUseSession])

        let selection = ScreenTimeContinuousUsePreferences.selection
        guard ScreenTimeContinuousUsePreferences.isEnabled,
              !selection.applicationTokens.isEmpty
        else {
            return
        }

        let configuration = ScreenTimeContinuousUsePreferences.configuration
        let event = usageEvent(
            applications: selection.applicationTokens,
            thresholdMinutes: configuration.remainingThresholdMinutes
        )
        try center.startMonitoring(
            .dayTimelineContinuousUseSession,
            during: oneShotSchedule(
                startingAt: now,
                durationMinutes: configuration.sessionDurationMinutes
            ),
            events: [.dayTimelineContinuousUseTargetReached: event]
        )
    }

    private static func usageEvent(
        applications: Set<ApplicationToken>,
        thresholdMinutes: Int
    ) -> DeviceActivityEvent {
        if #available(iOS 17.4, *) {
            return DeviceActivityEvent(
                applications: applications,
                threshold: DateComponents(minute: thresholdMinutes),
                includesPastActivity: false
            )
        }
        return DeviceActivityEvent(
            applications: applications,
            threshold: DateComponents(minute: thresholdMinutes)
        )
    }

    private static func oneShotSchedule(
        startingAt now: Date,
        durationMinutes: Int
    ) -> DeviceActivitySchedule {
        let calendar = Calendar.current
        let start = now.addingTimeInterval(2)
        let end = calendar.date(
            byAdding: .minute,
            value: durationMinutes,
            to: start
        ) ?? start.addingTimeInterval(TimeInterval(durationMinutes * 60))
        let components: Set<Calendar.Component> = [
            .calendar, .timeZone, .year, .month, .day, .hour, .minute, .second,
        ]
        return DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(components, from: start),
            intervalEnd: calendar.dateComponents(components, from: end),
            repeats: false
        )
    }
}

@MainActor
enum ScreenTimeContinuousUseCoordinator {
    static var isAuthorized: Bool {
        switch AuthorizationCenter.shared.authorizationStatus {
        case .approved, .approvedWithDataAccess:
            true
        case .denied, .notDetermined:
            false
        @unknown default:
            false
        }
    }

    @discardableResult
    static func reconcile() -> String? {
        let selection = ScreenTimeContinuousUsePreferences.selection
        let decision = ScreenTimeContinuousUsePolicy.decision(
            enabled: ScreenTimeContinuousUsePreferences.isEnabled,
            isAuthorized: isAuthorized,
            selectedApplicationCount: selection.applicationTokens.count
        )

        ScreenTimeContinuousUseMonitorController.stop()
        ScreenTimeContinuousUsePreferences.notifiedSessionIdentifier = nil

        guard decision == .armSeed else {
            return nil
        }

        do {
            try ScreenTimeContinuousUseMonitorController.armSeed()
            return nil
        } catch {
            ScreenTimeContinuousUsePreferences.isEnabled = false
            ScreenTimeContinuousUseMonitorController.stop()
            return error.localizedDescription
        }
    }

    static func stop() {
        ScreenTimeContinuousUsePreferences.isEnabled = false
        ScreenTimeContinuousUsePreferences.notifiedSessionIdentifier = nil
        ScreenTimeContinuousUseMonitorController.stop()
    }
}
#endif
