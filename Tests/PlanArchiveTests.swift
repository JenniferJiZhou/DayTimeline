import Foundation
import SwiftData

// The production helper lives in TasksView; unrelated to plan visibility.
enum TinyTaskPresentation {
    static func isVisible(_ task: PersistedTinyTaskItem, on day: Date, calendar: Calendar = .current) -> Bool { true }
}

@main
enum PlanArchiveTests {
    @MainActor
    static func main() throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: DayTimelineSchemaV1.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let store = CalendarStore(modelContext: container.mainContext)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 10, day: 5, hour: 10))!
        let next = calendar.date(byAdding: .day, value: 7, to: start)!
        let range = DateInterval(start: start.addingTimeInterval(-1), end: next.addingTimeInterval(3601))
        let plan = ScheduledEvent(id: UUID(), title: "Study", category: store.categories[0], startTime: start, endTime: start.addingTimeInterval(3600))
        store.addScheduledEvent(plan)
        precondition(store.scheduledEventOccurrencesForNormalTimeline(in: range, calendar: calendar).count == 1)
        precondition(store.setScheduledEventArchived(id: plan.id, occurrenceStartTime: start, archived: true))
        precondition(store.scheduledEventOccurrencesForNormalTimeline(in: range, calendar: calendar).isEmpty)
        precondition(store.scheduledEventOccurrences(in: range, calendar: calendar).first?.isArchived == true, "Compare must retain archived plans")
        // A new store/context must see the saved archive, not just the UI cache.
        let reloaded = CalendarStore(modelContext: ModelContext(container))
        precondition(reloaded.scheduledEvent(id: plan.id)?.archivedAt != nil)
        precondition(store.setScheduledEventArchived(id: plan.id, occurrenceStartTime: start, archived: false))
        precondition(store.scheduledEventOccurrencesForNormalTimeline(in: range, calendar: calendar).count == 1)

        var series = plan
        series.id = UUID()
        series.repeatRule = .weekly
        store.addScheduledEvent(series)
        precondition(store.setScheduledEventArchived(id: series.id, occurrenceStartTime: start, archived: true))
        precondition(store.setScheduledEventArchived(id: series.id, occurrenceStartTime: start.addingTimeInterval(0.0004), archived: true))
        let visible = store.scheduledEventOccurrencesForNormalTimeline(in: range, calendar: calendar).filter { $0.event.id == series.id }
        precondition(visible.count == 1 && visible[0].occurrenceStartTime == next, "Only the selected occurrence is archived")
        precondition(store.scheduledEvent(id: series.id)?.archivedOccurrenceStartTimes?.count == 1, "Repeated archive is idempotent")
        precondition(store.scheduledEventOccurrences(in: range, calendar: calendar).filter { $0.event.id == series.id }.count == 2)
        precondition(store.setScheduledEventArchived(id: series.id, occurrenceStartTime: start, archived: false))

        let actual = ActualSession(id: UUID(), title: "Partial study", category: plan.category,
            startTime: start, endTime: start.addingTimeInterval(600), linkedScheduledEventId: series.id,
            plannedOccurrenceStartTime: start, plannedOccurrenceEndTime: series.endTime, plannedTitleSnapshot: series.title)
        precondition(store.addActualSession(actual))
        precondition(store.setScheduledEventArchived(id: series.id, occurrenceStartTime: start, archived: true))
        precondition(store.actualSession(id: actual.id) == actual, "Archiving must not modify Actual")
        precondition(store.setScheduledEventArchived(id: series.id, occurrenceStartTime: start, archived: false))
        precondition(!store.scheduledEventOccurrencesForNormalTimeline(in: range, calendar: calendar).contains { $0.event.id == series.id && $0.occurrenceStartTime == start }, "Restore must preserve the existing logged-plan visibility rule")

        // Older exported plans have neither archive key and must still decode.
        let encoded = try JSONEncoder().encode(plan)
        var json = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        json.removeValue(forKey: "archivedAt")
        json.removeValue(forKey: "archivedOccurrenceStartTimes")
        let legacy = try JSONDecoder().decode(ScheduledEvent.self, from: JSONSerialization.data(withJSONObject: json))
        precondition(!legacy.isArchived(startingAt: start))
        print("PASS: archive, restore, recurrence isolation, persistence, Actual preservation, legacy decoding")
    }
}
