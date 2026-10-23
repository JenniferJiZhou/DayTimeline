import Foundation
import SwiftData

enum TinyTaskPresentation {
    static func isVisible(_ task: PersistedTinyTaskItem, on day: Date, calendar: Calendar = .current) -> Bool { true }
}

@main
enum PlanActualAssociationTests {
    @MainActor static func main() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: DayTimelineSchemaV1.self), configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let store = CalendarStore(modelContext: container.mainContext)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 16))!
        let category = store.categories[0]
        let plan = ScheduledEvent(id: UUID(), title: "Lecture", category: category, startTime: start, endTime: start.addingTimeInterval(7200))
        store.addScheduledEvent(plan)
        let savedPlan = store.scheduledEvent(id: plan.id)
        let link = ScheduledPlanLink(event: plan)
        let one = ActualSession(id: UUID(), title: "My own title", category: category, startTime: start.addingTimeInterval(10800), endTime: start.addingTimeInterval(14820), note: "Keep this", locationName: "Library",
            offTask: ActualOffTask(mode: .partial, ranges: [.init(start: 600, end: 1200)]))
        let two = ActualSession(id: UUID(), title: "Second part", category: category, startTime: start.addingTimeInterval(86400), endTime: start.addingTimeInterval(88400))
        precondition(store.addActualSessions([one, two]))
        precondition(store.actualSession(id: one.id)?.offTask == one.offTask, "saving Actual must retain partial annotations")
        let receipt = try store.associateActualSessions([one.id, two.id], with: link)
        precondition(store.actualSessionsLinked(to: link).count == 2)
        let linked = store.actualSession(id: one.id)!
        precondition(PlannedOccurrenceComparisonPolicy.uniqueSnapshots(store.actualSessionsLinked(to: link)).count == 1, "Compare must display one plan for two Actual sessions")
        precondition(linked.title == one.title && linked.startTime == one.startTime && linked.endTime == one.endTime && linked.note == one.note && linked.category == one.category)
        precondition(store.scheduledEvent(id: plan.id) == savedPlan)
        let repeated = try store.associateActualSessions([one.id, one.id], with: link)
        precondition(repeated.changes.isEmpty, "Repeated linking must be idempotent")
        let reread = CalendarStore(modelContext: ModelContext(container))
        precondition(reread.actualSessionsLinked(to: link).count == 2, "Batch links must persist")
        let deselect = try store.associateActualSessions([one.id], with: link, replaceSelection: true)
        precondition(store.actualSessionsLinked(to: link).map(\.id) == [one.id], "Deselection must only unlink omitted Actuals")
        precondition(store.actualSession(id: two.id) == two, "Deselection must keep the original Actual record")
        try store.undoActualAssociation(deselect)
        precondition(store.actualSessionsLinked(to: link).count == 2)
        try store.undoActualAssociation(receipt)
        precondition(store.actualSession(id: one.id) == one && store.actualSession(id: two.id) == two)
        do {
            _ = try store.associateActualSessions([one.id, UUID()], with: link)
            preconditionFailure("A missing selection must reject the complete batch")
        } catch TimelineSessionInteractionError.missingRecord {}
        precondition(store.actualSession(id: one.id) == one)

        var otherPlan = plan
        otherPlan.id = UUID()
        otherPlan.title = "Other plan"
        store.addScheduledEvent(otherPlan)
        let otherLink = ScheduledPlanLink(event: otherPlan)
        _ = try store.associateActualSessions([one.id], with: otherLink)
        do {
            _ = try store.associateActualSessions([two.id, one.id], with: link)
            preconditionFailure("Another plan must not be silently replaced")
        } catch TimelineSessionInteractionError.alreadyLinked {}
        precondition(store.actualSession(id: two.id) == two, "Conflicts must not partially commit")
        let replace = try store.associateActualSessions([one.id, two.id], with: link, allowReassignment: true)
        try store.undoActualAssociation(replace)
        precondition(ActualPlanLinkState(session: store.actualSession(id: one.id)!).matches(otherLink))
        let unlink = try store.unlinkActualSession(one.id)
        precondition(store.actualSession(id: one.id) == one)
        try store.undoActualAssociation(unlink)
        precondition(ActualPlanLinkState(session: store.actualSession(id: one.id)!).matches(otherLink))
        let staleUndo = try store.associateActualSessions([one.id], with: link, allowReassignment: true)
        _ = try store.associateActualSessions([one.id], with: otherLink, allowReassignment: true)
        do {
            try store.undoActualAssociation(staleUndo)
            preconditionFailure("Undo must not overwrite a later reassignment")
        } catch TimelineSessionInteractionError.changedRecord {}
        precondition(ActualPlanLinkState(session: store.actualSession(id: one.id)!).matches(otherLink))

        let reference = TimelineSessionReference(kind: .actual, sourceID: one.id, start: one.startTime, end: one.endTime, title: one.title)
        let newStart = calendar.date(bySettingHour: 14, minute: 35, second: 0, of: start)!
        let move = try store.moveTimelineSession(reference, to: newStart)
        precondition(store.actualSession(id: one.id)!.endTime == newStart.addingTimeInterval(4020), "Moving must preserve the exact 67-minute duration")
        try store.undoTimelineMove(move)
        precondition(store.actualSession(id: one.id)!.startTime == one.startTime)

        var series = plan
        series.id = UUID()
        series.repeatRule = .weekly
        store.addScheduledEvent(series)
        _ = try store.associateActualSessions([two.id], with: ScheduledPlanLink(event: series), allowReassignment: true)
        let next = calendar.date(byAdding: .day, value: 7, to: start)!
        let occurrence = TimelineSessionReference(kind: .plan, sourceID: series.id, start: start, end: plan.endTime, title: series.title)
        let unmovedPlan = try store.moveTimelineSession(occurrence, to: start)
        precondition(unmovedPlan.detachedPlan == nil && unmovedPlan.moved.sourceID == series.id, "Dropping in the original position must not detach a recurring occurrence")
        let movedPlan = try store.moveTimelineSession(occurrence, to: newStart)
        precondition(store.actualSession(id: two.id)?.linkedScheduledEventId == movedPlan.moved.sourceID)
        precondition(store.actualSession(id: two.id)?.plannedOccurrenceStartTime == newStart)
        precondition(store.scheduledEvent(id: movedPlan.moved.sourceID)?.repeatRule == EventRepeatRule.none)
        precondition(store.scheduledEventOccurrences(on: next, calendar: calendar).contains { $0.event.id == series.id }, "Moving one lecture must retain the following week")
        try store.undoTimelineMove(movedPlan)
        precondition(store.actualSession(id: two.id)?.linkedScheduledEventId == series.id)
        precondition(store.actualSession(id: two.id)?.plannedOccurrenceStartTime == start)
        precondition(store.scheduledEvent(id: movedPlan.moved.sourceID) == nil)
        precondition(store.scheduledEventOccurrences(on: start, calendar: calendar).contains { $0.event.id == series.id && $0.occurrenceStartTime == start })
        let ordinaryReference = TimelineSessionReference(kind: .plan, sourceID: plan.id, start: plan.startTime, end: plan.endTime, title: plan.title)
        let ordinaryMove = try store.moveTimelineSession(ordinaryReference, to: newStart)
        let newlyLogged = ActualSession(id: UUID(), title: "Logged after moving", category: category, startTime: newStart, endTime: newStart.addingTimeInterval(1200), linkedScheduledEventId: plan.id, plannedOccurrenceStartTime: newStart, plannedOccurrenceEndTime: ordinaryMove.moved.end, plannedTitleSnapshot: plan.title)
        precondition(store.addActualSession(newlyLogged))
        do {
            try store.undoTimelineMove(ordinaryMove)
            preconditionFailure("An old move Undo must not invalidate an Actual logged afterward")
        } catch TimelineSessionInteractionError.changedRecord {}
        precondition(store.scheduledEvent(id: plan.id)?.startTime == newStart)
        precondition(store.actualSession(id: newlyLogged.id) == newlyLogged)
        _ = try store.unlinkActualSession(newlyLogged.id)
        try store.undoTimelineMove(ordinaryMove)
        precondition(store.scheduledEvent(id: plan.id)?.startTime == start)
        let snapped = TimelineSessionDragPolicy.snappedStart(on: start, y: 14.6 * 56, hourHeight: 56, grabOffset: 0, calendar: calendar)
        precondition(calendar.component(.minute, from: snapped) == 35)
        try store.setActualOffTask(id: one.id, configuration: .init(mode: .whole))
        let fresh = CalendarStore(modelContext: ModelContext(container))
        precondition(fresh.actualSession(id: one.id)?.offTask == .init(mode: .whole))
        let unchangedNote = store.actualSession(id: one.id)?.note
        do {
            try store.setActualOffTask(id: one.id, configuration: .init(mode: .partial, ranges: [.init(start: -10, end: 500)]))
            preconditionFailure("An out-of-session annotation must not be saved")
        } catch TimelineSessionInteractionError.invalidTime {}
        precondition(store.actualSession(id: one.id)?.offTask == .init(mode: .whole))
        try store.setActualOffTask(id: one.id, configuration: nil)
        precondition(store.actualSession(id: one.id)?.offTask == nil)
        precondition(store.actualSession(id: one.id)?.note == unchangedNote)
        print("PASS: existing records, atomic batches, reassign, unlink, undo, persistence, duration, single recurrence, 5-minute snap")
    }
}
