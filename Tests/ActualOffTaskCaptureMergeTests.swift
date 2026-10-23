import Foundation
import SwiftData

enum TinyTaskPresentation {
    static func isVisible(_ task: PersistedTinyTaskItem, on day: Date, calendar: Calendar = .current) -> Bool { true }
}

@main enum ActualOffTaskCaptureMergeTests {
    @MainActor static func main() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: DayTimelineSchemaV1.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = CalendarStore(modelContext: container.mainContext)
        let category = store.categories[0]
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let one = ActualSession(id: UUID(), title: "Example App", category: category,
            startTime: base.addingTimeInterval(300), endTime: base.addingTimeInterval(1200),
            originRawValue: "appCapture",
            offTask: .init(mode: .partial, ranges: [.init(start: 600, end: 900)], intensity: 0.25))
        let two = ActualSession(id: UUID(), title: "Example App", category: category,
            startTime: base.addingTimeInterval(1260), endTime: base.addingTimeInterval(2400),
            originRawValue: "appCapture", offTask: .init(mode: .whole, intensity: 0.75))
        precondition(store.addActualSessions([one, two]))
        let pending = PersistedPendingAppSession(templateId: UUID(), titleSnapshot: "Example App",
            symbolNameSnapshot: "app", colorNameSnapshot: "blue", startAt: base,
            endAt: base.addingTimeInterval(1320), state: .ready)
        container.mainContext.insert(pending)
        try container.mainContext.save()
        try store.confirmAppCaptureSession(id: pending.id, title: "Example App", startTime: base,
            endTime: base.addingTimeInterval(1320), category: category)
        let merged = store.actualSession(id: one.id)!
        precondition(merged.startTime == base && merged.endTime == base.addingTimeInterval(2400))
        precondition(merged.offTask?.ranges == [.init(start: 900, end: 1200, intensity: 0.25), .init(start: 1260, end: 2400, intensity: 0.75)],
            "capture merging must preserve absolute annotated minutes from every merged record")
        precondition(store.actualSession(id: two.id) == nil)
        let reader = CalendarStore(modelContext: ModelContext(container))
        precondition(reader.actualSession(id: one.id)?.offTask == merged.offTask)
        print("PASS: capture merge rebases partial minutes and retains deleted candidates' annotations")
    }
}
