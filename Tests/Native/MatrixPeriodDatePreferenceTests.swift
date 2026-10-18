import Foundation
import SwiftData
@testable import DayTimeline

@MainActor @main enum MatrixPeriodDatePreferenceTests {
    static func main() throws {
        let schema = Schema([PersistedMatrix.self, PersistedMatrixPeriod.self,
            PersistedMatrixRow.self, PersistedMatrixItem.self, PersistedMatrixTransition.self])
        let container = try ModelContainer(for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = ModelContext(container)
        let store = MatrixStore(modelContext: context)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let mid = start.addingTimeInterval(7 * 86_400)
        let end = mid.addingTimeInterval(7 * 86_400)
        let matrixID = UUID()
        let row = MatrixRowSnapshot(id: UUID(), matrixID: matrixID, name: "Course",
                                   lifeCategoryID: UUID(), sortOrder: 0)
        let periods = [
            MatrixPeriodSnapshot(id: UUID(), title: "Week 1", startDate: start,
                                endDateExclusive: mid, sortOrder: 0),
            MatrixPeriodSnapshot(id: UUID(), title: "Recess", startDate: mid,
                                endDateExclusive: end, sortOrder: 1)
        ]
        var draft = MatrixConfigurationDraft(matrixID: matrixID, name: "Date preference",
            startDate: start, endDateExclusive: end, periodGenerationMode: .custom,
            rows: [row], periods: periods)
        precondition(!draft.showPeriodDateRanges && !PersistedMatrix().showPeriodDateRanges,
                     "Existing and newly created matrices must retain title-only display by default")
        draft.showPeriodDateRanges = true
        try store.createMatrix(from: draft, now: start)
        precondition(store.matrix?.showPeriodDateRanges == true,
                     "Creating a Matrix must retain its selected date-range display option")
        let firstRead = try ModelContext(container).fetch(FetchDescriptor<PersistedMatrix>()).only
        precondition(firstRead.showPeriodDateRanges)
        try store.createItem(title: "Read chapter", note: "", rowID: row.id,
                             periodID: periods[0].id, now: start)
        let item = store.items.only
        let originalItems = store.items
        let originalPeriods = store.periods
        let originalRows = store.rows
        let transitionsBefore = try ModelContext(container).fetch(FetchDescriptor<PersistedMatrixTransition>()).count

        var edit = store.matrix!
        edit.showPeriodDateRanges = false
        let impact = try store.previewConfigurationChange(edit)
        precondition(impact == MatrixEditImpact(),
                     "A display-only edit must not remap any tasks")
        try store.applyConfigurationChange(edit, now: start.addingTimeInterval(1))
        precondition(store.matrix?.showPeriodDateRanges == false)
        let reloaded = MatrixStore(modelContext: ModelContext(container))
        precondition(reloaded.matrix?.showPeriodDateRanges == false)
        precondition(reloaded.items == originalItems && reloaded.items.contains(where: { $0.id == item.id }))
        precondition(reloaded.periods == originalPeriods && reloaded.rows == originalRows)
        let transitionsAfter = try ModelContext(container).fetch(FetchDescriptor<PersistedMatrixTransition>()).count
        precondition(transitionsAfter == transitionsBefore)

        edit.showPeriodDateRanges = true
        try store.applyConfigurationChange(edit, now: start.addingTimeInterval(2))
        let enabledAgain = MatrixStore(modelContext: ModelContext(container))
        precondition(enabledAgain.matrix?.showPeriodDateRanges == true)
        precondition(enabledAgain.items == originalItems && enabledAgain.periods == originalPeriods)
        try verifyFileRoundTrip(schema: schema)
        print("PASS: Matrix date display defaults, creation/edit/reload round trips, and unchanged task dates/history")
    }

    private static func verifyFileRoundTrip(schema: Schema) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("matrix-date-preference-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("verification.store")
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        try autoreleasepool {
            let disk = try ModelContainer(for: schema, configurations: [configuration])
            let context = ModelContext(disk)
            context.insert(PersistedMatrix(name: "Reopen check", showPeriodDateRanges: true))
            try context.save()
        }
        let reopened = try ModelContainer(for: schema, configurations: [configuration])
        let saved = try ModelContext(reopened).fetch(FetchDescriptor<PersistedMatrix>()).only
        precondition(saved.showPeriodDateRanges && saved.name == "Reopen check",
                     "The flag must survive reopening a private test store, not only an in-memory reload")
    }
}

private extension Array {
    var only: Element { precondition(count == 1); return self[0] }
}
