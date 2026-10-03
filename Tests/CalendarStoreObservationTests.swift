import Foundation
import SwiftData

// Pins the Observation contract of the calendar store that views rely on:
// cached queries must keep their readers subscribed even on a cache hit, reading
// a query must not notify other readers, every reload bumps contentRevision once,
// and memo edits saved through another context reach memo readers.

// The store only needs this helper from Views/TasksView.swift, which is not part
// of this test's compile; every memo is visible on every day for these checks.
enum TinyTaskPresentation {
    static func isVisible(_ task: PersistedTinyTaskItem, on displayedDay: Date, calendar: Calendar = .current) -> Bool {
        true
    }
}

private final class ChangeFlag: @unchecked Sendable {
    var fired = false
}

@main
enum CalendarStoreObservationTests {
    @MainActor
    static func main() throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: DayTimelineSchemaV1.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let store = CalendarStore(modelContext: container.mainContext)
        let category = store.categories.first!
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: .now)
        let week = DateInterval(start: day, end: calendar.date(byAdding: .day, value: 7, to: day)!)
        let nine = calendar.date(byAdding: .hour, value: 9, to: day)!

        // Returns whether `mutate` notified a reader of `read`. The read runs
        // twice first so the second, tracked read is a cache hit.
        func notifies(_ label: String, read: () -> Void, mutate: () -> Void) -> Bool {
            read()
            let flag = ChangeFlag()
            withObservationTracking(read) { flag.fired = true }
            mutate()
            return flag.fired
        }
        func expect(_ condition: Bool, _ message: String) {
            precondition(condition, message)
            print("PASS", message)
        }

        let plan = ScheduledEvent(
            id: UUID(), title: "Daily", category: category,
            startTime: nine, endTime: nine.addingTimeInterval(3600), repeatRule: .daily
        )
        expect(notifies("occurrences(in:)", read: { _ = store.scheduledEventOccurrences(in: week, calendar: calendar) }) {
            store.addScheduledEvent(plan)
        }, "a cache hit on scheduledEventOccurrences(in:) still subscribes to plan changes")

        var renamed = plan
        renamed.title = "Daily renamed"
        expect(notifies("normal timeline", read: { _ = store.timedScheduledEventOccurrencesForNormalTimeline(on: day, calendar: calendar) }) {
            store.updateScheduledEvent(renamed)
        }, "a cache hit on the normal-timeline query still subscribes to plan changes")

        let log = ActualSession(
            id: UUID(), title: "Did it", category: category,
            startTime: nine, endTime: nine.addingTimeInterval(3600),
            note: nil, locationName: nil,
            linkedScheduledEventId: plan.id, plannedOccurrenceStartTime: nine
        )
        expect(notifies("normal timeline vs logs", read: { _ = store.scheduledEventOccurrencesForNormalTimeline(in: week, calendar: calendar) }) {
            _ = store.addActualSession(log)
        }, "a cache hit on the normal-timeline query still subscribes to logged sessions")
        expect(!store.timedScheduledEventOccurrencesForNormalTimeline(on: day, calendar: calendar).contains { $0.event.id == plan.id },
               "the logged occurrence left the normal timeline (caches were invalidated)")

        var moved = log
        moved.endTime = nine.addingTimeInterval(1800)
        expect(notifies("actualSessions(on:)", read: { _ = store.actualSessions(on: day, calendar: calendar) }) {
            store.updateActualSession(moved)
        }, "a cache hit on actualSessions(on:) still subscribes to session changes")
        expect(notifies("actualSessions(in:)", read: { _ = store.actualSessions(in: week) }) {
            store.deleteActualSession(id: log.id)
        }, "a cache hit on actualSessions(in:) still subscribes to session changes")
        expect(notifies("isScheduledOccurrenceLogged", read: { _ = store.isScheduledOccurrenceLogged(eventId: plan.id, occurrenceStartTime: nine) }) {
            _ = store.addActualSession(log)
        }, "isScheduledOccurrenceLogged subscribes to session changes")

        // Reading queries must not notify anyone, including other readers of the
        // same queries: the caches are not tracked.
        let quiet = ChangeFlag()
        withObservationTracking {
            _ = store.scheduledEventOccurrences(in: week, calendar: calendar)
            _ = store.timedScheduledEventOccurrencesForNormalTimeline(on: day, calendar: calendar)
            _ = store.actualSessions(on: day, calendar: calendar)
            _ = store.actualSessions(in: week)
            _ = store.isScheduledOccurrenceLogged(eventId: plan.id, occurrenceStartTime: nine)
            _ = store.contentRevision
        } onChange: { quiet.fired = true }
        let otherDay = calendar.date(byAdding: .day, value: 3, to: day)!
        _ = store.scheduledEventOccurrences(in: DateInterval(start: otherDay, duration: 86_400), calendar: calendar)
        _ = store.scheduledEventOccurrencesForNormalTimeline(on: otherDay, calendar: calendar)
        _ = store.actualSessions(on: otherDay, calendar: calendar)
        _ = store.actualSessions(in: DateInterval(start: otherDay, duration: 86_400))
        _ = store.isScheduledOccurrenceLogged(eventId: plan.id, occurrenceStartTime: otherDay)
        expect(!quiet.fired, "running cached queries does not notify any reader")

        // A reader of the logged-occurrence index depends on sessions only, so a
        // plan edit (which drops every cache) must not notify it.
        let loggedOnly = ChangeFlag()
        withObservationTracking {
            _ = store.isScheduledOccurrenceLogged(eventId: plan.id, occurrenceStartTime: nine)
        } onChange: { loggedOnly.fired = true }
        renamed.title = "Daily renamed again"
        store.updateScheduledEvent(renamed)
        expect(!loggedOnly.fired, "a plan edit does not notify readers that only check logged occurrences")

        // A reload that changes nothing bumps contentRevision exactly once and
        // does not notify readers of the data arrays.
        let before = store.contentRevision
        let arrays = ChangeFlag()
        withObservationTracking {
            _ = store.scheduledEvents
            _ = store.sessionsRevision
            _ = store.actualSessions(in: week)
            _ = store.categories
            _ = store.deadlines
            _ = store.timeContext
        } onChange: { arrays.fired = true }
        store.refreshFromPersistentStore()
        expect(store.contentRevision == before &+ 1, "a reload bumps contentRevision exactly once")
        expect(!arrays.fired, "a reload that changes no data notifies no data reader")

        // A memo edited through a separate context (as the command inbox and a
        // CloudKit import do) reaches memo readers after the next reload.
        store.createTinyTask(title: "Memo", targetDate: day, targetTime: nil)
        let memoID = store.tinyTasks.first { $0.title == "Memo" }!.id
        let memoFlag = ChangeFlag()
        withObservationTracking { _ = store.tinyTasks } onChange: { memoFlag.fired = true }
        let other = ModelContext(container)
        let otherMemo = try other.fetch(FetchDescriptor<PersistedTinyTaskItem>()).first { $0.id == memoID }!
        otherMemo.title = "Memo edited elsewhere"
        try other.save()
        store.refreshFromPersistentStore()
        expect(memoFlag.fired, "a memo edited in another context notifies tinyTasks readers on reload")
        expect(store.tinyTasks.first { $0.id == memoID }?.title == "Memo edited elsewhere", "the reloaded memo has the new title")

        let unchangedMemo = ChangeFlag()
        withObservationTracking { _ = store.tinyTasks } onChange: { unchangedMemo.fired = true }
        store.refreshFromPersistentStore()
        expect(!unchangedMemo.fired, "a reload with unchanged memos does not notify tinyTasks readers")

        // The week timeline refreshes on contentRevision; every path that changes
        // store data outside reload() must bump it, and must refresh the time
        // context. A time-zone switch stands in for midnight here.
        let originalZone = NSTimeZone.default
        let otherZone = TimeZone(identifier: store.timeContext.timeZoneIdentifier == "Pacific/Auckland" ? "America/Los_Angeles" : "Pacific/Auckland")!
        NSTimeZone.default = otherZone
        let revisionBeforeTimer = store.contentRevision
        let timer = PersistedActiveTimer(modeRawValue: "stopwatch", title: "Timer", stateRawValue: "completed")
        container.mainContext.insert(timer)
        let timerLog = ActualSession(
            id: UUID(), title: "Timer log", category: category,
            startTime: nine, endTime: nine.addingTimeInterval(600),
            note: nil, locationName: nil, linkedScheduledEventId: nil
        )
        expect(store.saveTimerCompletion(
            sessions: [timerLog], linkedItemSelection: nil, projectProgressText: "",
            completedAt: nine.addingTimeInterval(600), timer: timer
        ), "a timer completion saves")
        expect(store.contentRevision == revisionBeforeTimer &+ 1, "a timer completion bumps contentRevision exactly once")
        expect(store.timeContext.timeZoneIdentifier == otherZone.identifier, "a timer completion refreshes the time context")

        NSTimeZone.default = originalZone
        let revisionBeforeZone = store.contentRevision
        store.invalidateDeadlineProjection()
        expect(store.contentRevision == revisionBeforeZone &+ 1, "a time-zone change bumps contentRevision exactly once")
        expect(store.timeContext.timeZoneIdentifier == TimeZone.current.identifier, "a time-zone change refreshes the time context")

        // At launch the store loads in init, then the first screen and the active
        // scene ask again; asks within two seconds of a reload are skipped.
        store.refreshFromPersistentStore()
        let afterReload = store.contentRevision
        store.refreshFromPersistentStoreIfStale()
        store.refreshFromPersistentStoreIfStale()
        expect(store.contentRevision == afterReload, "refreshes right after a reload are skipped")
        Thread.sleep(forTimeInterval: 2.1)
        store.refreshFromPersistentStoreIfStale()
        expect(store.contentRevision == afterReload &+ 1, "a refresh two seconds later reloads")

        print("CalendarStore observation tests passed")
    }
}
