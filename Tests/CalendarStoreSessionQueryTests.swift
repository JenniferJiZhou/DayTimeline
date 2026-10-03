import Foundation
import SwiftData

// Differential test for every query the calendar store answers about logged
// sessions: the store's answer must equal a brute-force answer computed straight
// from the database, across days, weeks, months, a year, month boundaries and
// sessions that cross midnight or a month end, and it must stay equal after
// every kind of change (store edits, a timer completion, an edit saved through
// another context followed by a reload). It does not care how the store loads
// or caches sessions, so it pins behaviour while that changes.

// The store only needs this helper from Views/TasksView.swift, which is not part
// of this test's compile.
enum TinyTaskPresentation {
    static func isVisible(_ task: PersistedTinyTaskItem, on displayedDay: Date, calendar: Calendar = .current) -> Bool {
        true
    }
}

private struct Row: Equatable, CustomStringConvertible {
    var id: UUID
    var title: String
    var categoryID: UUID
    var start: Date
    var end: Date
    var description: String { "\(title)@\(start.timeIntervalSinceReferenceDate)" }
}

@main
enum CalendarStoreSessionQueryTests {
    @MainActor
    static func main() throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: DayTimelineSchemaV1.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let context = container.mainContext
        let store = CalendarStore(modelContext: context)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let categories = store.categories
        precondition(categories.count >= 3, "default categories are seeded")

        // Anchor near a month boundary so day windows cross it.
        let anchor = calendar.date(from: DateComponents(year: 2026, month: 3, day: 30, hour: 0))!
        let firstDay = calendar.date(byAdding: .day, value: -200, to: anchor)!

        // Repeating plans to log against.
        var plans: [ScheduledEvent] = []
        for index in 0..<6 {
            let start = calendar.date(byAdding: .hour, value: 7 + index * 2, to: firstDay)!
            let plan = ScheduledEvent(
                id: UUID(), title: "Plan \(index)", category: categories[index % categories.count],
                startTime: start, endTime: start.addingTimeInterval(3_600),
                repeatRule: index.isMultiple(of: 2) ? .daily : .weekly
            )
            store.addScheduledEvent(plan)
            plans.append(plan)
        }

        // About 700 sessions over 400 days, including equal starts, sessions that
        // cross midnight and month ends, logged plan occurrences (some 0.5 s off,
        // inside the match tolerance) and sessions linked to tasks.
        var sessions: [ActualSession] = []
        var generator = SplitMix64(seed: 42)
        for dayOffset in stride(from: 0, to: 400, by: 1) where generator.next() % 7 != 0 {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: firstDay)!
            let count = Int(generator.next() % 3) + 1
            for slot in 0..<count {
                let startMinute = Int(generator.next() % (24 * 60))
                let start = day.addingTimeInterval(TimeInterval(startMinute * 60))
                let length = TimeInterval((Int(generator.next() % 240) + 5) * 60)
                var session = ActualSession(
                    id: UUID(), title: "S\(dayOffset)-\(slot)",
                    category: categories[Int(generator.next() % UInt64(categories.count))],
                    startTime: start, endTime: start.addingTimeInterval(length),
                    note: nil, locationName: nil, linkedScheduledEventId: nil
                )
                if slot == 1 { // same start as another session, different end
                    session.startTime = day.addingTimeInterval(9 * 3_600)
                    session.endTime = session.startTime.addingTimeInterval(TimeInterval(slot) * 900 + 600)
                }
                if generator.next() % 5 == 0 {
                    let plan = plans[Int(generator.next() % UInt64(plans.count))]
                    if let occurrence = store.scheduledEventOccurrences(on: day, calendar: calendar)
                        .first(where: { $0.event.id == plan.id }) {
                        session.linkedScheduledEventId = plan.id
                        session.plannedOccurrenceStartTime = occurrence.occurrenceStartTime
                            .addingTimeInterval(generator.next() % 2 == 0 ? 0 : 0.5)
                        session.plannedOccurrenceEndTime = occurrence.occurrenceEndTime
                    }
                }
                if generator.next() % 6 == 0 {
                    session.linkedTaskKindRaw = "project"
                    session.linkedTaskId = "task-\(generator.next() % 4)"
                }
                sessions.append(session)
            }
        }
        // Explicit boundary cases.
        let monthEnd = calendar.date(from: DateComponents(year: 2026, month: 3, day: 31, hour: 23))!
        sessions.append(ActualSession(id: UUID(), title: "cross-month", category: categories[0],
                                      startTime: monthEnd, endTime: monthEnd.addingTimeInterval(3 * 3_600),
                                      note: nil, locationName: nil, linkedScheduledEventId: nil))
        sessions.append(ActualSession(id: UUID(), title: "multi-day", category: categories[1],
                                      startTime: anchor.addingTimeInterval(-36 * 3_600), endTime: anchor.addingTimeInterval(40 * 3_600),
                                      note: nil, locationName: nil, linkedScheduledEventId: nil))
        precondition(store.addActualSessions(sessions), "seed sessions saved")
        print("seeded \(sessions.count) sessions, \(plans.count) plans")

        func allPersisted() -> [PersistedActualSession] {
            (try? context.fetch(FetchDescriptor<PersistedActualSession>())) ?? []
        }
        func referenceRows(in interval: DateInterval) -> [Row] {
            let fallback = store.categories.first { $0.name == "Other" } ?? store.categories[0]
            let known = Set(store.categories.map(\.id))
            return allPersisted()
                .filter { $0.startTime < interval.end && $0.endTime > interval.start }
                .sorted { $0.startTime == $1.startTime ? $0.endTime < $1.endTime : $0.startTime < $1.startTime }
                .map { Row(id: $0.id, title: $0.title, categoryID: known.contains($0.categoryId) ? $0.categoryId : fallback.id,
                           start: $0.startTime, end: $0.endTime) }
        }
        func rows(_ sessions: [ActualSession]) -> [Row] {
            sessions.map { Row(id: $0.id, title: $0.title, categoryID: $0.category.id, start: $0.startTime, end: $0.endTime) }
        }
        func referenceLogged(eventID: UUID, start: Date) -> Bool {
            allPersisted().contains {
                PlannedEventOccurrenceMatchPolicy.matches(
                    loggedEventID: $0.linkedScheduledEventId,
                    loggedOccurrenceStart: $0.plannedOccurrenceStartTime,
                    eventID: eventID, occurrenceStart: start
                )
            }
        }
        func overlap(_ row: Row, _ interval: DateInterval) -> TimeInterval {
            max(0, min(row.end, interval.end).timeIntervalSince(max(row.start, interval.start)))
        }

        var checks = 0
        func verify(_ label: String) {
            // Every day for 80 days around the month boundary.
            for offset in -40..<40 {
                let day = calendar.date(byAdding: .day, value: offset, to: anchor)!
                let interval = calendar.dateInterval(of: .day, for: day)!
                precondition(rows(store.actualSessions(on: day, calendar: calendar)) == referenceRows(in: interval),
                             "[\(label)] actualSessions(on:) differs on \(day)")
                checks += 1
            }
            // Weeks and months across the whole range, plus one year.
            var intervals: [DateInterval] = []
            var cursor = firstDay
            while cursor < calendar.date(byAdding: .day, value: 400, to: firstDay)! {
                intervals.append(calendar.dateInterval(of: .weekOfYear, for: cursor)!)
                cursor = calendar.date(byAdding: .day, value: 7, to: cursor)!
            }
            cursor = firstDay
            for _ in 0..<14 {
                intervals.append(calendar.dateInterval(of: .month, for: cursor)!)
                cursor = calendar.date(byAdding: .month, value: 1, to: cursor)!
            }
            intervals.append(DateInterval(start: firstDay, end: calendar.date(byAdding: .year, value: 1, to: firstDay)!))
            for interval in intervals {
                let expected = referenceRows(in: interval)
                precondition(rows(store.actualSessions(in: interval)) == expected,
                             "[\(label)] actualSessions(in:) differs for \(interval)")
                let expectedTotal = expected.reduce(0) { $0 + overlap($1, interval) }
                precondition(abs(store.totalActualDuration(in: interval) - expectedTotal) < 0.001,
                             "[\(label)] totalActualDuration differs for \(interval)")
                var expectedByCategory: [UUID: TimeInterval] = [:]
                for row in expected where overlap(row, interval) > 0 {
                    expectedByCategory[row.categoryID, default: 0] += overlap(row, interval)
                }
                let actualByCategory = Dictionary(uniqueKeysWithValues: store.actualDurationByCategory(in: interval).map { ($0.category.id, $0.duration) })
                precondition(actualByCategory.keys.sorted { $0.uuidString < $1.uuidString } == expectedByCategory.keys.sorted { $0.uuidString < $1.uuidString }
                             && actualByCategory.allSatisfy { abs($0.value - expectedByCategory[$0.key]!) < 0.001 },
                             "[\(label)] actualDurationByCategory differs for \(interval)")
                checks += 3
            }
            // Logged-occurrence filtering and the per-occurrence check.
            for interval in intervals.prefix(30) {
                let all = store.scheduledEventOccurrences(in: interval, calendar: calendar)
                let expected = all.filter { !referenceLogged(eventID: $0.event.id, start: $0.occurrenceStartTime) }
                precondition(store.scheduledEventOccurrencesForNormalTimeline(in: interval, calendar: calendar).map(\.id) == expected.map(\.id),
                             "[\(label)] normal-timeline occurrences differ for \(interval)")
                for occurrence in all.prefix(20) {
                    precondition(store.isScheduledOccurrenceLogged(eventId: occurrence.event.id, occurrenceStartTime: occurrence.occurrenceStartTime)
                                 == referenceLogged(eventID: occurrence.event.id, start: occurrence.occurrenceStartTime),
                                 "[\(label)] isScheduledOccurrenceLogged differs")
                    checks += 1
                }
                checks += 1
            }
            // Planned-occurrence overlap (Day view compare mode), logged plans in a
            // window (check-in notifications) and task history (focus items).
            for offset in stride(from: -40, to: 40, by: 3) {
                let interval = calendar.dateInterval(of: .day, for: calendar.date(byAdding: .day, value: offset, to: anchor)!)!
                let expectedIDs = allPersisted()
                    .filter { ($0.plannedOccurrenceStartTime.map { $0 < interval.end } ?? false)
                        && ($0.plannedOccurrenceEndTime.map { $0 > interval.start } ?? false) }
                    .sorted { $0.startTime == $1.startTime ? $0.endTime < $1.endTime : $0.startTime < $1.startTime }
                    .map(\.id)
                precondition(store.actualSessionsWithPlannedOccurrence(overlapping: interval).map(\.id) == expectedIDs,
                             "[\(label)] planned-overlap query differs on \(interval)")
                let expectedLogged = Set(allPersisted()
                    .filter { $0.linkedScheduledEventId != nil
                        && ($0.plannedOccurrenceStartTime.map { $0 >= interval.start && $0 <= interval.end } ?? false) }
                    .map(\.id))
                precondition(Set(store.actualSessionsLoggingPlans(startingIn: interval).map(\.id)) == expectedLogged,
                             "[\(label)] logged-plans query differs on \(interval)")
                checks += 2
            }
            for taskIndex in 0..<4 {
                let taskID = "task-\(taskIndex)"
                let expected = allPersisted()
                    .filter { $0.linkedTaskKindRaw == "project" && $0.linkedTaskId == taskID }
                    .sorted { $0.startTime == $1.startTime ? $0.endTime < $1.endTime : $0.startTime < $1.startTime }
                    .map(\.id)
                precondition(store.actualSessions(linkedTaskKind: "project", linkedTaskId: taskID).map(\.id) == expected,
                             "[\(label)] task-history query differs for \(taskID)")
                checks += 1
            }
            // Lookup by id.
            for persisted in allPersisted().prefix(40) {
                precondition(store.actualSession(id: persisted.id)?.title == persisted.title,
                             "[\(label)] actualSession(id:) differs")
                checks += 1
            }
            print("PASS \(label)")
        }

        verify("seeded")

        // The full sweep reads so many windows that caches churn. These spot
        // checks warm a few windows right before a change and re-ask right after,
        // so a cache that misses an invalidation is caught.
        let anchorDay = calendar.dateInterval(of: .day, for: anchor)!
        let anchorWeek = calendar.dateInterval(of: .weekOfYear, for: anchor)!
        let anchorMonth = calendar.dateInterval(of: .month, for: anchor)!
        let previousMonth = calendar.dateInterval(of: .month, for: calendar.date(byAdding: .day, value: -10, to: anchor)!)!
        func warm() {
            _ = store.actualSessions(on: anchor, calendar: calendar)
            _ = store.actualSessions(in: anchorWeek)
            _ = store.actualSessions(in: anchorMonth)
            _ = store.actualSessions(in: previousMonth)
            _ = store.totalActualDuration(in: anchorMonth)
            _ = store.scheduledEventOccurrencesForNormalTimeline(in: anchorWeek, calendar: calendar)
            for occurrence in store.scheduledEventOccurrences(in: anchorDay, calendar: calendar) {
                _ = store.isScheduledOccurrenceLogged(eventId: occurrence.event.id, occurrenceStartTime: occurrence.occurrenceStartTime)
            }
        }
        func spot(_ label: String) {
            precondition(rows(store.actualSessions(on: anchor, calendar: calendar)) == referenceRows(in: anchorDay), "[\(label)] stale day")
            precondition(rows(store.actualSessions(in: anchorWeek)) == referenceRows(in: anchorWeek), "[\(label)] stale week")
            precondition(rows(store.actualSessions(in: anchorMonth)) == referenceRows(in: anchorMonth), "[\(label)] stale month")
            precondition(rows(store.actualSessions(in: previousMonth)) == referenceRows(in: previousMonth), "[\(label)] stale previous month")
            let expectedTotal = referenceRows(in: anchorMonth).reduce(0) { $0 + overlap($1, anchorMonth) }
            precondition(abs(store.totalActualDuration(in: anchorMonth) - expectedTotal) < 0.001, "[\(label)] stale month total")
            let weekOccurrences = store.scheduledEventOccurrences(in: anchorWeek, calendar: calendar)
            precondition(store.scheduledEventOccurrencesForNormalTimeline(in: anchorWeek, calendar: calendar).map(\.id)
                         == weekOccurrences.filter { !referenceLogged(eventID: $0.event.id, start: $0.occurrenceStartTime) }.map(\.id),
                         "[\(label)] stale normal timeline")
            for occurrence in store.scheduledEventOccurrences(in: anchorDay, calendar: calendar) {
                precondition(store.isScheduledOccurrenceLogged(eventId: occurrence.event.id, occurrenceStartTime: occurrence.occurrenceStartTime)
                             == referenceLogged(eventID: occurrence.event.id, start: occurrence.occurrenceStartTime), "[\(label)] stale logged check")
            }
            print("PASS spot check \(label)")
        }

        // Store edits: add, move across a month boundary, delete.
        let added = ActualSession(id: UUID(), title: "added", category: categories[2],
                                  startTime: anchor.addingTimeInterval(3_600), endTime: anchor.addingTimeInterval(7_200),
                                  note: nil, locationName: nil, linkedScheduledEventId: nil)
        warm()
        _ = store.addActualSession(added)
        spot("after add")
        verify("after add")
        var moved = added
        moved.startTime = anchor.addingTimeInterval(-10 * 86_400)
        moved.endTime = moved.startTime.addingTimeInterval(1_800)
        warm()
        store.updateActualSession(moved)
        spot("after moving a session to the previous month")
        verify("after moving a session to the previous month")
        warm()
        store.deleteActualSession(id: added.id)
        spot("after delete")
        verify("after delete")

        // Logging a plan occurrence must flip the logged check.
        let occurrence = store.scheduledEventOccurrences(on: anchor, calendar: calendar).first!
        let logged = ActualSession(id: UUID(), title: "logged", category: categories[0],
                                   startTime: occurrence.occurrenceStartTime, endTime: occurrence.occurrenceEndTime,
                                   note: nil, locationName: nil, linkedScheduledEventId: occurrence.event.id,
                                   plannedOccurrenceStartTime: occurrence.occurrenceStartTime,
                                   plannedOccurrenceEndTime: occurrence.occurrenceEndTime)
        warm()
        _ = store.addActualSession(logged)
        spot("after logging a plan occurrence")
        verify("after logging a plan occurrence")

        // A timer completion appends without a reload.
        let timer = PersistedActiveTimer(modeRawValue: "stopwatch", title: "Timer", stateRawValue: "completed")
        context.insert(timer)
        let timerLog = ActualSession(id: UUID(), title: "timer", category: categories[1],
                                     startTime: anchor.addingTimeInterval(5 * 3_600), endTime: anchor.addingTimeInterval(6 * 3_600),
                                     note: nil, locationName: nil, linkedScheduledEventId: nil)
        warm()
        precondition(store.saveTimerCompletion(sessions: [timerLog], linkedItemSelection: nil, projectProgressText: "",
                                               completedAt: timerLog.endTime, timer: timer))
        spot("after a timer completion")
        verify("after a timer completion")

        // Edits saved through another context (command inbox, CloudKit import)
        // become visible after a reload.
        let other = ModelContext(container)
        let foreign = try other.fetch(FetchDescriptor<PersistedActualSession>()).first { $0.title == "S200-0" }!
        foreign.title = "edited elsewhere"
        foreign.startTime = foreign.startTime.addingTimeInterval(-3_600)
        other.insert(PersistedActualSession(title: "inserted elsewhere", categoryId: categories[0].id,
                                            startTime: anchor.addingTimeInterval(2 * 3_600), endTime: anchor.addingTimeInterval(3 * 3_600)))
        let doomed = try other.fetch(FetchDescriptor<PersistedActualSession>()).first { $0.title == "S199-0" }
        if let doomed { other.delete(doomed) }
        try other.save()
        warm()
        store.refreshFromPersistentStore()
        spot("after edits from another context and a reload")
        verify("after edits from another context and a reload")

        print("CalendarStore session query tests passed (\(checks) checks)")
    }
}

private struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
