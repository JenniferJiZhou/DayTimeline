import Foundation
import SwiftData

// The review prompt and its check-in notifications used to read the store's
// normal-timeline occurrences for intervals ending at the current second. They
// now read one day-aligned window and filter it. This differential test pins
// that the answers are unchanged across many times of day (including the exact
// second a plan ends, logged and in-progress plans, archived, excluded and
// all-day plans and every repeat kind), that the window stays the same all day
// so the store's per-window caches are reused, and that the ledger snapshot is
// read once per pass.

// The store only needs this helper from Views/TasksView.swift, which is not part
// of this test's compile.
enum TinyTaskPresentation {
    static func isVisible(_ task: PersistedTinyTaskItem, on displayedDay: Date, calendar: Calendar = .current) -> Bool {
        true
    }
}

private struct Row: Equatable, CustomStringConvertible {
    var eventID: UUID
    var start: Date
    var end: Date
    var description: String { "\(eventID.uuidString.prefix(4))@\(start.timeIntervalSinceReferenceDate)" }

    init(_ occurrence: ScheduledEventOccurrence) {
        eventID = occurrence.event.id
        start = occurrence.occurrenceStartTime
        end = occurrence.occurrenceEndTime
    }
}

@main
enum PlannedEventReviewSelectionTests {
    @MainActor
    static func main() throws {
        try checkSelectionMatchesNormalTimeline()
        checkWindowIsStableAndCovers()
        checkLedgerSnapshot()
        print("PlannedEventReviewSelectionTests passed")
    }

    @MainActor
    private static func checkSelectionMatchesNormalTimeline() throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: DayTimelineSchemaV1.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let store = CalendarStore(modelContext: container.mainContext)
        let calendar = Calendar.current
        let categories = store.categories
        precondition(!categories.isEmpty, "default categories are seeded")

        let today = calendar.date(from: DateComponents(year: 2026, month: 10, day: 20))!
        let longAgo = calendar.date(byAdding: .day, value: -400, to: today)!
        func at(_ day: Date, hour: Int, minute: Int = 0) -> Date {
            calendar.date(byAdding: .minute, value: hour * 60 + minute, to: day)!
        }

        var plans: [ScheduledEvent] = []
        func plan(
            _ title: String, start: Date, minutes: Int, rule: EventRepeatRule = .none,
            configure: (inout ScheduledEvent) -> Void = { _ in }
        ) -> ScheduledEvent {
            var event = ScheduledEvent(
                id: UUID(), title: title, category: categories[plans.count % categories.count],
                startTime: start, endTime: start.addingTimeInterval(TimeInterval(minutes * 60)),
                repeatRule: rule
            )
            configure(&event)
            store.addScheduledEvent(event)
            plans.append(event)
            return event
        }

        let daily = plan("Daily", start: at(longAgo, hour: 7), minutes: 60, rule: .daily) {
            $0.excludedOccurrenceStartTimes = [at(today, hour: 7)]
        }
        let weekly = plan("Weekly", start: at(longAgo, hour: 21, minute: 30), minutes: 150, rule: .weekly)
        _ = plan("Biweekly", start: at(longAgo, hour: 12), minutes: 45, rule: .biweekly)
        _ = plan("Every 3 days", start: at(longAgo, hour: 23), minutes: 120, rule: .custom) {
            $0.customRepeatUnitRawValue = CustomRepeatUnit.day.rawValue
            $0.customRepeatInterval = 3
        }
        _ = plan("Mon and Wed", start: at(longAgo, hour: 18), minutes: 30, rule: .custom) {
            $0.customRepeatUnitRawValue = CustomRepeatUnit.week.rawValue
            $0.customRepeatWeekdayValues = [2, 4]
        }
        _ = plan("Monthly", start: at(longAgo, hour: 9), minutes: 90, rule: .custom) {
            $0.customRepeatUnitRawValue = CustomRepeatUnit.month.rawValue
            $0.customRepeatMonthDayValues = [19, 21]
        }
        _ = plan("Ended daily", start: at(longAgo, hour: 10), minutes: 30, rule: .daily) {
            $0.repeatEndDate = at(today, hour: 0)
        }
        let oneOff = plan("One-off", start: at(today, hour: 13, minute: 15), minutes: 50)
        _ = plan("All day", start: today, minutes: 24 * 60) { $0.isAllDay = true }
        let longPlan = plan("Long", start: at(today, hour: -3), minutes: 30 * 60)
        precondition(store.setScheduledEventArchived(id: daily.id, occurrenceStartTime: at(today, hour: 31), archived: true))

        // Logged occurrences: exact start, inside the 1 s tolerance, the plan in
        // progress at most probes, and one logged at the edge of the lookback.
        let logged: [(ScheduledEvent, Date)] = [
            (daily, at(today, hour: 31)),
            (weekly, at(today, hour: -24 * 6 + 21, minute: 30)),
            (oneOff, at(today, hour: 13, minute: 15).addingTimeInterval(0.5)),
            (longPlan, at(today, hour: -3)),
            (daily, at(today, hour: 55)),
        ]
        for (event, occurrenceStart) in logged {
            var session = ActualSession(
                id: UUID(), title: event.title, category: event.category,
                startTime: occurrenceStart, endTime: occurrenceStart.addingTimeInterval(600),
                note: nil, locationName: nil, linkedScheduledEventId: event.id
            )
            session.plannedOccurrenceStartTime = occurrenceStart
            session.plannedOccurrenceEndTime = occurrenceStart.addingTimeInterval(3_600)
            precondition(store.addActualSession(session))
        }

        // Probe times: every 53 minutes over three days at varying seconds, plus
        // the exact end of every occurrence on those days and a second either side.
        var probes: [Date] = []
        for step in 0..<(3 * 24 * 60 / 53) {
            probes.append(at(today, hour: 0, minute: step * 53).addingTimeInterval(TimeInterval(step * 7 % 60)))
        }
        let probeDays = DateInterval(start: today, end: calendar.date(byAdding: .day, value: 3, to: today)!)
        for occurrence in store.scheduledEventOccurrences(in: probeDays) {
            for offset in [-1.0, 0, 1] {
                probes.append(occurrence.occurrenceEndTime.addingTimeInterval(offset))
                probes.append(occurrence.occurrenceStartTime.addingTimeInterval(PlannedEventReviewSelection.lookback + offset))
            }
        }

        var comparedCandidates = 0
        var comparedNotifications = 0
        for now in probes {
            let window = PlannedEventReviewSelection.storeWindow(now: now)
            let occurrences = store.scheduledEventOccurrences(in: window)
            let links = store.actualSessionsLoggingPlans(startingIn: window)

            let candidateInterval = PlannedEventReviewSelection.candidateInterval(now: now)
            let expectedCandidates = store.scheduledEventOccurrencesForNormalTimeline(in: candidateInterval).map(Row.init)
            let candidates = PlannedEventReviewSelection.unloggedOccurrences(
                in: candidateInterval, occurrences: occurrences, loggedPlanSessions: links
            ).map(Row.init)
            precondition(candidates == expectedCandidates, "candidates at \(now): \(candidates) vs \(expectedCandidates)")
            comparedCandidates += candidates.count

            let notificationInterval = PlannedEventReviewSelection.notificationInterval(now: now)!
            let expectedNotifications = store.scheduledEventOccurrencesForNormalTimeline(in: notificationInterval).map(Row.init)
            let notifications = PlannedEventReviewSelection.unloggedOccurrences(
                in: notificationInterval, occurrences: occurrences, loggedPlanSessions: links
            ).map(Row.init)
            precondition(notifications == expectedNotifications, "notifications at \(now) differ")
            comparedNotifications += notifications.count
        }
        precondition(comparedCandidates > probes.count, "probes cover real candidates")
        precondition(comparedNotifications > 1_000, "probes cover a year of notifications")
        print("selection matched at \(probes.count) times (\(comparedCandidates) candidates, \(comparedNotifications) notifications)")
    }

    private static func checkWindowIsStableAndCovers() {
        for zone in ["America/New_York", "Europe/London", "Asia/Shanghai", "Australia/Lord_Howe"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            // Days around both DST changes and a leap day.
            let days = [(2026, 3, 8), (2026, 3, 29), (2026, 10, 4), (2026, 11, 1), (2028, 2, 29), (2027, 2, 28)]
            for (year, month, day) in days {
                let dayStart = calendar.date(from: DateComponents(year: year, month: month, day: day))!
                let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart)!
                let expected = PlannedEventReviewSelection.storeWindow(now: dayStart, calendar: calendar)
                var now = dayStart
                while now < nextDay {
                    let window = PlannedEventReviewSelection.storeWindow(now: now, calendar: calendar)
                    precondition(window == expected, "\(zone): window changed during \(dayStart) at \(now)")

                    let candidates = PlannedEventReviewSelection.candidateInterval(now: now)
                    let notifications = PlannedEventReviewSelection.notificationInterval(now: now, calendar: calendar)!
                    precondition(window.start <= candidates.start.addingTimeInterval(-1), "\(zone): lookback at \(now)")
                    precondition(window.end >= notifications.end.addingTimeInterval(1), "\(zone): horizon at \(now)")
                    now = now.addingTimeInterval(599)
                }
            }
        }
    }

    private static func checkLedgerSnapshot() {
        let domain = ProcessInfo.processInfo.processName
        UserDefaults.standard.removePersistentDomain(forName: domain)
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }

        let eventID = UUID()
        let first = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let second = first.addingTimeInterval(86_400)
        PlannedEventReviewLedger.skip(eventID: eventID, occurrenceStartTime: first, occurrenceEndTime: first.addingTimeInterval(3_600))
        let firstKey = LocalNotificationService.plannedEventReviewKey(eventID: eventID, occurrenceStartTime: first)
        let secondKey = LocalNotificationService.plannedEventReviewKey(eventID: eventID, occurrenceStartTime: second)
        PlannedEventReviewLedger.markLogged(reviewKey: firstKey)

        let snapshot = PlannedEventReviewLedger.snapshot()
        precondition(snapshot.isSkipped(eventID: eventID, occurrenceStartTime: first)
            == PlannedEventReviewLedger.isSkipped(eventID: eventID, occurrenceStartTime: first))
        precondition(snapshot.isSkipped(eventID: eventID, occurrenceStartTime: first))
        precondition(!snapshot.isSkipped(eventID: eventID, occurrenceStartTime: second))
        precondition(snapshot.isLogged(reviewKey: firstKey) && !snapshot.isLogged(reviewKey: secondKey))

        // Later writes are not seen: the snapshot read the stored dictionaries
        // once, instead of on every lookup.
        PlannedEventReviewLedger.skip(eventID: eventID, occurrenceStartTime: second, occurrenceEndTime: second.addingTimeInterval(3_600))
        PlannedEventReviewLedger.markLogged(reviewKey: secondKey)
        precondition(PlannedEventReviewLedger.isSkipped(eventID: eventID, occurrenceStartTime: second))
        precondition(!snapshot.isSkipped(eventID: eventID, occurrenceStartTime: second))
        precondition(!snapshot.isLogged(reviewKey: secondKey))
        precondition(PlannedEventReviewLedger.snapshot().isLogged(reviewKey: secondKey))
    }
}
