import Foundation
import SwiftData

@MainActor
@main
enum HabitPersistenceTests {
    static func main() throws {
        let schema = Schema([PersistedHabit.self, PersistedHabitEntry.self])
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )

        // Defaults, as a record synced from a device that left fields unset would read.
        let blankHabit = PersistedHabit()
        precondition(blankHabit.title == "" && blankHabit.colorHex == "")
        precondition(blankHabit.sortOrder == 0 && !blankHabit.isArchived)
        let blankEntry = PersistedHabitEntry()
        precondition(blankEntry.dayKey == "" && blankEntry.note == "")
        precondition(blankEntry.isCompleted && blankEntry.dotSizeRawValue == "medium")
        precondition(!blankEntry.isIncomplete, "older completed/removal records must not become incomplete")

        let habitID = UUID(uuidString: "40000000-0000-0000-0000-000000000001")!
        let entryID = UUID(uuidString: "50000000-0000-0000-0000-000000000001")!
        let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
        let updatedAt = Date(timeIntervalSince1970: 1_800_000_100)

        let writer = ModelContext(container)
        writer.insert(PersistedHabit(
            id: habitID, title: "Read", colorHex: "#E07A5F", sortOrder: 2,
            isArchived: true, createdAt: createdAt, updatedAt: updatedAt
        ))
        writer.insert(PersistedHabitEntry(
            id: entryID, habitID: habitID, dayKey: "2026-10-17", isCompleted: false, isIncomplete: true,
            dotSizeRawValue: "large", note: "20 pages", createdAt: createdAt, updatedAt: updatedAt
        ))
        try writer.save()

        let reader = ModelContext(container)
        let habits = try reader.fetch(FetchDescriptor<PersistedHabit>())
        precondition(habits.count == 1)
        let habit = habits[0]
        precondition(habit.id == habitID && habit.title == "Read" && habit.colorHex == "#E07A5F")
        precondition(habit.sortOrder == 2 && habit.isArchived)
        precondition(habit.createdAt == createdAt && habit.updatedAt == updatedAt)

        let entries = try reader.fetch(FetchDescriptor<PersistedHabitEntry>())
        precondition(entries.count == 1)
        let entry = entries[0]
        precondition(entry.id == entryID && entry.habitID == habitID && entry.dayKey == "2026-10-17")
        precondition(!entry.isCompleted && entry.dotSizeRawValue == "large" && entry.note == "20 pages")
        precondition(entry.isIncomplete, "explicit incomplete status must survive a fresh-context read")
        precondition(entry.createdAt == createdAt && entry.updatedAt == updatedAt)

        // Day keys sort as dates, so a string range query selects a date window.
        for key in ["2026-09-30", "2026-10-01", "2026-10-31", "2026-11-01"] {
            writer.insert(PersistedHabitEntry(habitID: habitID, dayKey: key))
        }
        try writer.save()
        let first = "2026-10-01", last = "2026-10-31"
        let inWindow = try ModelContext(container).fetch(FetchDescriptor<PersistedHabitEntry>(
            predicate: #Predicate { $0.dayKey >= first && $0.dayKey <= last }
        ))
        precondition(Set(inWindow.map(\.dayKey)) == ["2026-10-01", "2026-10-17", "2026-10-31"])

        print("HabitPersistenceTests passed")
    }
}
