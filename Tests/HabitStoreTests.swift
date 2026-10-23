import Foundation
import SwiftData

struct InjectedSaveFailure: LocalizedError {
    var errorDescription: String? { "Disk is full." }
}

@MainActor
@main
enum HabitStoreTests {
    static var clock = Date(timeIntervalSince1970: 1_792_000_000)
    static var failNextSave = false

    static func main() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HabitStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("Habits.store")
        try testIncompleteRecords(at: directory.appendingPathComponent("Incomplete.store"))

        var container = try makeContainer(storeURL)
        var store = makeStore(container)
        let today = store.today
        let window = HabitDatePolicy.initialWindow(today: today)
        store.load(window: window)
        precondition(store.hasLoaded && store.activeHabits.isEmpty && store.cells.isEmpty)

        // Creating: validation, automatic color, placed last.
        expectError(.emptyTitle) { try store.createHabit(title: "  \n ") }
        precondition(store.activeHabits.isEmpty)
        let read = try store.createHabit(title: "  Read ")
        precondition(read.title == "Read" && read.colorHex == HabitPalette.swatches[0].hex)
        let run = try store.createHabit(title: "Run", colorHex: HabitPalette.swatches[2].hex)
        let stretch = try store.createHabit(title: "Stretch")
        precondition(stretch.colorHex == HabitPalette.swatches[1].hex, "first unused color")
        precondition(store.activeHabits.map(\.title) == ["Read", "Run", "Stretch"])
        precondition(store.activeHabits.map(\.sortOrder) == [0, 1, 2])
        precondition(store.lastError == nil)

        // Palette cycles once every color is taken.
        precondition(HabitPalette.nextColorHex(usedBy: HabitPalette.swatches.map(\.hex)) == HabitPalette.swatches[0].hex)
        precondition(HabitPalette.nextColorHex(usedBy: HabitPalette.swatches.map(\.hex) + [HabitPalette.swatches[0].hex.lowercased()])
                     == HabitPalette.swatches[1].hex)

        // Checking in: medium by default, repeated taps keep one record, future days refused.
        try store.checkIn(habitID: read.id, day: today)
        try store.checkIn(habitID: read.id, day: today)
        precondition(store.completedEntry(habitID: read.id, day: today)?.dotSize == .medium)
        precondition(try! entries(container, read.id, today).count == 1)
        let tomorrow = HabitDatePolicy.day(today, adding: 1)
        expectError(.futureDay) { try store.checkIn(habitID: read.id, day: tomorrow) }
        expectError(.futureDay) { try store.saveEntry(habitID: read.id, day: tomorrow, dotSize: .large, note: "") }
        precondition(try! entries(container, read.id, tomorrow).isEmpty)
        precondition(store.completedEntry(habitID: read.id, day: tomorrow) == nil)
        let yesterday = HabitDatePolicy.day(today, adding: -1)
        try store.checkIn(habitID: run.id, day: yesterday)
        precondition(store.completedEntry(habitID: run.id, day: yesterday) != nil)
        expectError(.habitMissing) { try store.checkIn(habitID: UUID(), day: today) }

        // Size and note survive reopening the store and container.
        advance()
        try store.saveEntry(habitID: read.id, day: today, dotSize: .large, note: "  20 pages \n")
        container = try makeContainer(storeURL)
        store = makeStore(container)
        store.load(window: window)
        let saved = store.completedEntry(habitID: read.id, day: today)
        precondition(saved?.dotSize == .large && saved?.note == "20 pages" && saved?.hasNote == true)
        let savedID = saved!.id

        // Cancelling empties the cell but keeps the record; checking in again reuses it without the old note.
        advance()
        try store.cancelCheckIn(habitID: read.id, day: today)
        precondition(store.completedEntry(habitID: read.id, day: today) == nil)
        precondition(store.cells[HabitCellKey(habitID: read.id, day: today)]?.isCompleted == false)
        precondition(try! entries(container, read.id, today).count == 1)
        advance()
        try store.checkIn(habitID: read.id, day: today)
        let again = store.completedEntry(habitID: read.id, day: today)
        precondition(again?.id == savedID && again?.note == "" && again?.dotSize == .medium)
        try store.cancelCheckIn(habitID: stretch.id, day: today) // Nothing to cancel.
        precondition(try! entries(container, stretch.id, today).isEmpty)

        // Archiving and restoring keep history; restored habits return last.
        try store.archiveHabit(id: run.id)
        precondition(store.activeHabits.map(\.title) == ["Read", "Stretch"])
        precondition(store.archivedHabits.map(\.title) == ["Run"])
        precondition(store.completedEntry(habitID: run.id, day: yesterday) != nil)
        try store.restoreHabit(id: run.id)
        precondition(store.activeHabits.map(\.title) == ["Read", "Stretch", "Run"])
        precondition(store.archivedHabits.isEmpty)
        precondition(store.completedEntry(habitID: run.id, day: yesterday) != nil)

        // Reordering is renumbered and persists.
        try store.moveHabit(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        precondition(store.activeHabits.map(\.title) == ["Run", "Read", "Stretch"])
        try store.moveHabit(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        precondition(store.activeHabits.map(\.title) == ["Read", "Stretch", "Run"])
        container = try makeContainer(storeURL)
        store = makeStore(container)
        store.load(window: window)
        precondition(store.activeHabits.map(\.title) == ["Read", "Stretch", "Run"])
        precondition(store.activeHabits.map(\.sortOrder) == [0, 1, 2])

        // A failed save publishes the error, leaves snapshots untouched, and a retry works.
        let cellsBefore = store.cells
        let habitsBefore = store.activeHabits
        failNextSave = true
        expectError(.saveFailed("Disk is full.")) { try store.saveEntry(habitID: read.id, day: today, dotSize: .small, note: "x") }
        precondition(store.cells == cellsBefore && store.activeHabits == habitsBefore)
        precondition(store.lastError?.errorDescription?.contains("Disk is full.") == true)
        failNextSave = true
        expectError(.saveFailed("Disk is full.")) { try store.createHabit(title: "Walk") }
        precondition(store.activeHabits == habitsBefore)
        try store.saveEntry(habitID: read.id, day: today, dotSize: .small, note: "x")
        precondition(store.lastError == nil)
        precondition(store.completedEntry(habitID: read.id, day: today)?.dotSize == .small)
        container = try makeContainer(storeURL)
        store = makeStore(container)
        store.load(window: window)
        precondition(store.activeHabits.count == 3, "failed create left nothing behind")

        // Duplicate copies from another device: one dot, newer cancel wins, edits update every copy.
        let day3 = HabitDatePolicy.day(today, adding: -3)
        advance()
        try store.checkIn(habitID: stretch.id, day: day3)
        let other = ModelContext(container)
        other.insert(PersistedHabitEntry(
            habitID: stretch.id, dayKey: day3.key, isCompleted: true, dotSizeRawValue: "large",
            note: "", createdAt: clock, updatedAt: clock.addingTimeInterval(-60)
        ))
        try other.save()
        store.refresh()
        precondition(try! entries(container, stretch.id, day3).count == 2)
        precondition(store.cells.keys.filter { $0.habitID == stretch.id && $0.day == day3 }.count == 1)
        precondition(store.completedEntry(habitID: stretch.id, day: day3)?.dotSize == .medium, "newer local copy wins")

        let cancelCopy = PersistedHabitEntry(
            habitID: stretch.id, dayKey: day3.key, isCompleted: false, dotSizeRawValue: "medium",
            note: "", createdAt: clock, updatedAt: clock.addingTimeInterval(600)
        )
        other.insert(cancelCopy)
        try other.save()
        store.refresh()
        precondition(store.completedEntry(habitID: stretch.id, day: day3) == nil, "newer cancel keeps old completed copies hidden")

        // The local clock is behind the remote cancel; the edit still wins and reaches every copy.
        try store.saveEntry(habitID: stretch.id, day: day3, dotSize: .large, note: "late")
        let copies = try entries(container, stretch.id, day3)
        precondition(copies.count == 3)
        precondition(copies.allSatisfy { $0.isCompleted && $0.dotSizeRawValue == "large" && $0.note == "late" })
        precondition(Set(copies.map(\.updatedAt)).count == 1)
        precondition(copies[0].updatedAt > clock.addingTimeInterval(600))
        precondition(store.completedEntry(habitID: stretch.id, day: day3)?.note == "late")

        // Changes made elsewhere appear after refresh.
        let renamed = try other.fetch(FetchDescriptor<PersistedHabit>()).first { $0.id == run.id }!
        renamed.title = "Run 5K"
        try other.save()
        precondition(store.activeHabits.contains { $0.title == "Run" })
        store.refresh()
        precondition(store.activeHabits.contains { $0.title == "Run 5K" })

        // Only the window is loaded; extending it loads more.
        let outside = HabitDatePolicy.day(window.first, adding: -10)
        other.insert(PersistedHabitEntry(habitID: read.id, dayKey: outside.key, createdAt: clock, updatedAt: clock))
        other.insert(PersistedHabitEntry(habitID: read.id, dayKey: "not-a-day", createdAt: clock, updatedAt: clock))
        try other.save()
        store.refresh()
        precondition(store.completedEntry(habitID: read.id, day: outside) == nil)
        precondition(store.cells.keys.allSatisfy { $0.day >= window.first && $0.day <= window.last })
        store.load(window: HabitDatePolicy.extendedBackward(window))
        precondition(store.completedEntry(habitID: read.id, day: outside) != nil)

        // Renaming checks the title too.
        expectError(.emptyTitle) { try store.updateHabit(id: read.id, title: " ", colorHex: read.colorHex) }
        try store.updateHabit(id: read.id, title: "Read Books", colorHex: HabitPalette.swatches[5].hex)
        precondition(store.activeHabits.first { $0.id == read.id }?.colorHex == HabitPalette.swatches[5].hex)

        print("HabitStoreTests passed")
    }

    // Catches confusing a removed record with an explicit incomplete one,
    // losing notes on status changes, and stale duplicate copies reappearing.
    static func testIncompleteRecords(at url: URL) throws {
        var container = try makeContainer(url)
        var store = makeStore(container)
        let today = store.today
        let window = HabitDatePolicy.initialWindow(today: today)
        store.load(window: window)
        let habit = try store.createHabit(title: "Read")
        let key = HabitCellKey(habitID: habit.id, day: today)
        precondition(store.recordedEntry(habitID: habit.id, day: today) == nil)

        try store.markIncomplete(habitID: habit.id, day: today)
        precondition(store.recordedEntry(habitID: habit.id, day: today)?.isIncomplete == true)
        precondition(store.completedEntry(habitID: habit.id, day: today) == nil)
        try store.saveEntry(habitID: habit.id, day: today, dotSize: .large,
                            note: "  Too tired today \n", isCompleted: false)
        container = try makeContainer(url)
        store = makeStore(container)
        store.load(window: window)
        let saved = store.recordedEntry(habitID: habit.id, day: today)!
        precondition(!saved.isCompleted && saved.isIncomplete && saved.note == "Too tired today")

        try store.checkIn(habitID: habit.id, day: today)
        let completed = store.completedEntry(habitID: habit.id, day: today)!
        precondition(completed.id == saved.id && !completed.isIncomplete)
        precondition(completed.note == "Too tired today" && completed.dotSize == .large)

        failNextSave = true
        expectError(.saveFailed("Disk is full.")) { try store.markIncomplete(habitID: habit.id, day: today) }
        precondition(store.cells[key] == completed, "failed status change must not publish")

        let other = ModelContext(container)
        other.insert(PersistedHabitEntry(habitID: habit.id, dayKey: today.key,
            note: "remote note", createdAt: clock, updatedAt: clock.addingTimeInterval(600)))
        try other.save()
        try store.markIncomplete(habitID: habit.id, day: today)
        let copies = try entries(container, habit.id, today)
        precondition(copies.count == 2 && copies.allSatisfy { !$0.isCompleted && $0.isIncomplete })
        precondition(copies.allSatisfy { $0.note == "remote note" && $0.updatedAt > clock.addingTimeInterval(600) })
        store.refresh()
        precondition(store.recordedEntry(habitID: habit.id, day: today)?.note == "remote note")

        try store.cancelCheckIn(habitID: habit.id, day: today)
        precondition(store.recordedEntry(habitID: habit.id, day: today) == nil)
        precondition(store.cells[key]?.isIncomplete == false, "clear must not leave an incomplete marker")
        try store.checkIn(habitID: habit.id, day: today)
        precondition(store.completedEntry(habitID: habit.id, day: today)?.note == "")

        let tomorrow = HabitDatePolicy.day(today, adding: 1)
        expectError(.futureDay) { try store.markIncomplete(habitID: habit.id, day: tomorrow) }
        expectError(.futureDay) {
            try store.saveEntry(habitID: habit.id, day: tomorrow, dotSize: .small, note: "", isCompleted: false)
        }
        precondition(try! entries(container, habit.id, tomorrow).isEmpty)
    }

    static func makeContainer(_ url: URL) throws -> ModelContainer {
        let schema = Schema([PersistedHabit.self, PersistedHabitEntry.self])
        return try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
        )
    }

    static func makeStore(_ container: ModelContainer) -> HabitStore {
        HabitStore(
            modelContainer: container,
            saveAction: { context in
                if failNextSave {
                    failNextSave = false
                    throw InjectedSaveFailure()
                }
                try context.save()
            },
            now: { clock }
        )
    }

    static func advance() {
        clock = clock.addingTimeInterval(5)
    }

    static func entries(_ container: ModelContainer, _ habitID: UUID, _ day: HabitDay) throws -> [PersistedHabitEntry] {
        let key = day.key
        return try ModelContext(container).fetch(FetchDescriptor<PersistedHabitEntry>(
            predicate: #Predicate { $0.habitID == habitID && $0.dayKey == key }
        ))
    }

    static func expectError(_ expected: HabitStoreError, _ body: () throws -> Any) {
        do {
            _ = try body()
            preconditionFailure("expected \(expected)")
        } catch let error as HabitStoreError {
            precondition(error == expected, "expected \(expected), got \(error)")
        } catch {
            preconditionFailure("unexpected \(error)")
        }
    }
}
