import Foundation
import UserNotifications

struct PlannedEventReviewNotification {
    var eventID: UUID
    var title: String
    var occurrenceStartTime: Date
    var occurrenceEndTime: Date
}

enum PlannedEventOccurrenceMatchPolicy {
    private static let timestampTolerance: TimeInterval = 1

    static func matches(
        loggedEventID: UUID?,
        loggedOccurrenceStart: Date?,
        eventID: UUID,
        occurrenceStart: Date
    ) -> Bool {
        guard loggedEventID == eventID,
              let loggedOccurrenceStart
        else {
            return false
        }

        return abs(loggedOccurrenceStart.timeIntervalSince(occurrenceStart)) <= timestampTolerance
    }
}

struct PlannedEventReviewResolutionTracker {
    private var processingKeys: Set<String> = []

    mutating func begin(_ reviewKey: String) -> Bool {
        processingKeys.insert(reviewKey).inserted
    }

    func isProcessing(_ reviewKey: String) -> Bool {
        processingKeys.contains(reviewKey)
    }

    mutating func finish(
        _ reviewKey: String,
        didSave: Bool,
        defaults: UserDefaults = .standard
    ) {
        processingKeys.remove(reviewKey)
        guard didSave else {
            return
        }

        PlannedEventReviewLedger.markLogged(
            reviewKey: reviewKey,
            defaults: defaults
        )
    }
}

extension Notification.Name {
    static let plannedEventLogActualRequested = Notification.Name(
        "DayTimeline.plannedEventLogActualRequested"
    )
    static let plannedEventReviewStateChanged = Notification.Name(
        "DayTimeline.plannedEventReviewStateChanged"
    )
}

enum LocalNotificationService {
    private static let center = UNUserNotificationCenter.current()
    private static let plannedEventNotificationPrefix = "planned-event-review."
    private static let plannedEventCategoryIdentifier = "PLANNED_EVENT_REVIEW"
    private static let plannedEventLogActionIdentifier = "PLANNED_EVENT_LOG_ACTUAL"
    private static let plannedEventSkipActionIdentifier = "PLANNED_EVENT_SKIP"
    private static let plannedEventIDUserInfoKey = "plannedEventID"
    private static let occurrenceStartUserInfoKey = "occurrenceStart"
    private static let occurrenceEndUserInfoKey = "occurrenceEnd"
    private static let focusTimerNotificationIdentifier = "focus-timer-completion"
    private static let continuousUseNotificationPrefix = "continuous-use-reminder."

    static func notificationSettings() async -> UNNotificationSettings {
        await withCheckedContinuation { continuation in
            center.getNotificationSettings { settings in
                continuation.resume(returning: settings)
            }
        }
    }

    static func requestAuthorizationIfNeeded() async -> Bool {
        let settings = await notificationSettings()

        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        #if os(iOS)
        case .ephemeral:
            return true
        #endif
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    continuation.resume(returning: granted)
                }
            }
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    static func scheduleMemoReminder(
        title: String,
        at remindAt: Date,
        identifier: String,
        calendar: Calendar = .current
    ) async -> Bool {
        await scheduleLocalReminder(
            identifier: identifier,
            title: "Memo reminder",
            body: title,
            at: remindAt,
            calendar: calendar
        )
    }

    static func scheduleLocalReminder(
        identifier: String,
        title: String,
        body: String,
        at remindAt: Date,
        calendar: Calendar = .current
    ) async -> Bool {
        guard remindAt > Date(),
              await requestAuthorizationIfNeeded()
        else {
            return false
        }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let dateComponents = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: remindAt
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        return await withCheckedContinuation { continuation in
            center.add(request) { error in
                continuation.resume(returning: error == nil)
            }
        }
    }

    static func cancelNotification(identifier: String) {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    static func replaceFocusTimerCompletionNotification(
        title: String,
        at endDate: Date
    ) async {
        cancelFocusTimerCompletionNotifications()
        let displayTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = await scheduleLocalReminder(
            identifier: focusTimerNotificationIdentifier,
            title: "Focus complete",
            body: displayTitle.isEmpty
                ? "Open DayTimeline to finish your focus session."
                : "\(displayTitle) is complete. Open DayTimeline to finish.",
            at: endDate
        )
    }

    static func cancelFocusTimerCompletionNotifications() {
        center.removePendingNotificationRequests(
            withIdentifiers: [focusTimerNotificationIdentifier]
        )
    }

    static func cancelContinuousUseReminderNotifications() {
        center.getPendingNotificationRequests { requests in
            let identifiers = requests
                .map(\.identifier)
                .filter { $0.hasPrefix(continuousUseNotificationPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
        }
        center.getDeliveredNotifications { notifications in
            let identifiers = notifications
                .map(\.request.identifier)
                .filter { $0.hasPrefix(continuousUseNotificationPrefix) }
            center.removeDeliveredNotifications(withIdentifiers: identifiers)
        }
    }

    static func registerPlannedEventReviewCategory() {
        let logAction = UNNotificationAction(
            identifier: plannedEventLogActionIdentifier,
            title: "Log Actual",
            options: [.foreground]
        )
        let skipAction = UNNotificationAction(
            identifier: plannedEventSkipActionIdentifier,
            title: "Skip",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: plannedEventCategoryIdentifier,
            actions: [logAction, skipAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    static func replacePlannedEventReviewNotifications(
        with notifications: [PlannedEventReviewNotification],
        calendar: Calendar = .current
    ) async {
        registerPlannedEventReviewCategory()

        let existingRequests = await pendingNotificationRequests()
        let existingIdentifiers = existingRequests
            .map(\.identifier)
            .filter { $0.hasPrefix(plannedEventNotificationPrefix) }
        if !existingIdentifiers.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: existingIdentifiers)
        }

        let upcomingNotifications = notifications
            .filter { $0.occurrenceEndTime > Date() }
            .sorted { $0.occurrenceEndTime < $1.occurrenceEndTime }
            .prefix(48)

        guard !upcomingNotifications.isEmpty,
              await requestAuthorizationIfNeeded()
        else {
            return
        }

        for notification in upcomingNotifications {
            let content = UNMutableNotificationContent()
            content.title = "Planned event ended"
            content.body = "Did you complete \(notification.title)?"
            content.sound = .default
            content.categoryIdentifier = plannedEventCategoryIdentifier
            content.userInfo = [
                plannedEventIDUserInfoKey: notification.eventID.uuidString,
                occurrenceStartUserInfoKey: notification.occurrenceStartTime.timeIntervalSinceReferenceDate,
                occurrenceEndUserInfoKey: notification.occurrenceEndTime.timeIntervalSinceReferenceDate,
            ]

            let dateComponents = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: notification.occurrenceEndTime
            )
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: dateComponents,
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: plannedEventNotificationIdentifier(
                    eventID: notification.eventID,
                    occurrenceStartTime: notification.occurrenceStartTime
                ),
                content: content,
                trigger: trigger
            )
            _ = await add(request)
        }
    }

    static func handlePlannedEventReviewResponse(_ response: UNNotificationResponse) -> Bool {
        let content = response.notification.request.content
        guard content.categoryIdentifier == plannedEventCategoryIdentifier,
              let payload = plannedEventPayload(from: content.userInfo)
        else {
            return false
        }

        switch response.actionIdentifier {
        case plannedEventSkipActionIdentifier:
            PlannedEventReviewLedger.skip(
                eventID: payload.eventID,
                occurrenceStartTime: payload.occurrenceStartTime,
                occurrenceEndTime: payload.occurrenceEndTime
            )
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .plannedEventReviewStateChanged, object: nil)
            }

        case plannedEventLogActionIdentifier, UNNotificationDefaultActionIdentifier:
            PlannedEventReviewLedger.requestLogActual(
                eventID: payload.eventID,
                occurrenceStartTime: payload.occurrenceStartTime
            )
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .plannedEventLogActualRequested,
                    object: nil,
                    userInfo: [
                        plannedEventIDUserInfoKey: payload.eventID.uuidString,
                        occurrenceStartUserInfoKey: payload.occurrenceStartTime.timeIntervalSinceReferenceDate,
                    ]
                )
            }

        default:
            break
        }

        return true
    }

    static func plannedEventReviewKey(
        eventID: UUID,
        occurrenceStartTime: Date
    ) -> String {
        let milliseconds = Int64(
            (occurrenceStartTime.timeIntervalSinceReferenceDate * 1_000).rounded()
        )
        return "\(eventID.uuidString).\(milliseconds)"
    }

    static func plannedEventReviewKey(from notification: Notification) -> String? {
        guard let eventIDString = notification.userInfo?[plannedEventIDUserInfoKey] as? String,
              let eventID = UUID(uuidString: eventIDString),
              let startValue = notification.userInfo?[occurrenceStartUserInfoKey] as? Double
        else {
            return nil
        }

        return plannedEventReviewKey(
            eventID: eventID,
            occurrenceStartTime: Date(timeIntervalSinceReferenceDate: startValue)
        )
    }

    private static func plannedEventNotificationIdentifier(
        eventID: UUID,
        occurrenceStartTime: Date
    ) -> String {
        plannedEventNotificationPrefix + plannedEventReviewKey(
            eventID: eventID,
            occurrenceStartTime: occurrenceStartTime
        )
    }

    private static func plannedEventPayload(
        from userInfo: [AnyHashable: Any]
    ) -> (eventID: UUID, occurrenceStartTime: Date, occurrenceEndTime: Date)? {
        guard let eventIDString = userInfo[plannedEventIDUserInfoKey] as? String,
              let eventID = UUID(uuidString: eventIDString),
              let startValue = userInfo[occurrenceStartUserInfoKey] as? Double,
              let endValue = userInfo[occurrenceEndUserInfoKey] as? Double
        else {
            return nil
        }

        return (
            eventID,
            Date(timeIntervalSinceReferenceDate: startValue),
            Date(timeIntervalSinceReferenceDate: endValue)
        )
    }

    private static func pendingNotificationRequests() async -> [UNNotificationRequest] {
        await withCheckedContinuation { continuation in
            center.getPendingNotificationRequests { requests in
                continuation.resume(returning: requests)
            }
        }
    }

    private static func add(_ request: UNNotificationRequest) async -> Bool {
        await withCheckedContinuation { continuation in
            center.add(request) { error in
                continuation.resume(returning: error == nil)
            }
        }
    }
}

enum PlannedEventReviewLedger {
    private static let skippedOccurrencesKey = "plannedEventReview.skippedOccurrences.v1"
    private static let loggedOccurrencesKey = "plannedEventReview.loggedOccurrences.v1"
    private static let requestedLogActualKey = "plannedEventReview.requestedLogActual.v1"

    static func skip(
        eventID: UUID,
        occurrenceStartTime: Date,
        occurrenceEndTime: Date
    ) {
        var skippedOccurrences = storedOccurrences()
        let key = LocalNotificationService.plannedEventReviewKey(
            eventID: eventID,
            occurrenceStartTime: occurrenceStartTime
        )
        skippedOccurrences[key] = occurrenceEndTime.timeIntervalSinceReferenceDate
        UserDefaults.standard.set(skippedOccurrences, forKey: skippedOccurrencesKey)
    }

    static func isSkipped(eventID: UUID, occurrenceStartTime: Date) -> Bool {
        let key = LocalNotificationService.plannedEventReviewKey(
            eventID: eventID,
            occurrenceStartTime: occurrenceStartTime
        )
        return storedOccurrences()[key] != nil
    }

    static func markLogged(
        reviewKey: String,
        handledAt: Date = .now,
        defaults: UserDefaults = .standard
    ) {
        var loggedOccurrences = storedLoggedOccurrences(defaults: defaults)
        loggedOccurrences[reviewKey] = handledAt.timeIntervalSinceReferenceDate
        defaults.set(loggedOccurrences, forKey: loggedOccurrencesKey)
    }

    static func isLogged(
        reviewKey: String,
        defaults: UserDefaults = .standard
    ) -> Bool {
        storedLoggedOccurrences(defaults: defaults)[reviewKey] != nil
    }

    static func purgeEntries(endingBefore cutoff: Date) {
        let cutoffValue = cutoff.timeIntervalSinceReferenceDate
        let retained = storedOccurrences().filter { $0.value >= cutoffValue }
        UserDefaults.standard.set(retained, forKey: skippedOccurrencesKey)

        let retainedLogged = storedLoggedOccurrences().filter { $0.value >= cutoffValue }
        UserDefaults.standard.set(retainedLogged, forKey: loggedOccurrencesKey)
    }

    static func requestLogActual(eventID: UUID, occurrenceStartTime: Date) {
        UserDefaults.standard.set(
            LocalNotificationService.plannedEventReviewKey(
                eventID: eventID,
                occurrenceStartTime: occurrenceStartTime
            ),
            forKey: requestedLogActualKey
        )
    }

    static func takeRequestedLogActualKey() -> String? {
        guard let key = UserDefaults.standard.string(forKey: requestedLogActualKey) else {
            return nil
        }
        UserDefaults.standard.removeObject(forKey: requestedLogActualKey)
        return key
    }

    private static func storedOccurrences() -> [String: Double] {
        let values = UserDefaults.standard.dictionary(forKey: skippedOccurrencesKey) ?? [:]
        return values.reduce(into: [:]) { result, pair in
            if let number = pair.value as? NSNumber {
                result[pair.key] = number.doubleValue
            }
        }
    }

    private static func storedLoggedOccurrences(
        defaults: UserDefaults = .standard
    ) -> [String: Double] {
        let values = defaults.dictionary(forKey: loggedOccurrencesKey) ?? [:]
        return values.reduce(into: [:]) { result, pair in
            if let number = pair.value as? NSNumber {
                result[pair.key] = number.doubleValue
            }
        }
    }
}
