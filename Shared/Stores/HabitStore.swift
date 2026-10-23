import Foundation
import Observation
import SwiftData

enum HabitStoreError: LocalizedError, Equatable {
    case emptyTitle
    case habitMissing
    case futureDay
    case loadFailed(String)
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyTitle:
            "A habit name is required."
        case .habitMissing:
            "The habit could not be found."
        case .futureDay:
            "Future days cannot be checked in yet."
        case let .loadFailed(message):
            "Habits could not be loaded: \(message)"
        case let .saveFailed(message):
            "The habit change could not be saved: \(message)"
        }
    }
}

/// Reads and writes Habits through its own short-lived contexts, so a failed
/// save never rolls back unsaved Calendar or Matrix edits in the main context,
/// and every read sees changes another device has synced in.
@MainActor
@Observable
final class HabitStore {
    private(set) var activeHabits: [HabitSnapshot] = []
    private(set) var archivedHabits: [HabitSnapshot] = []
    /// The resolved entry of every cell in the window, cancelled ones included.
    private(set) var cells: [HabitCellKey: HabitEntrySnapshot] = [:]
    private(set) var window: HabitDayWindow?
    private(set) var hasLoaded = false
    private(set) var lastError: HabitStoreError?

    @ObservationIgnored private let modelContainer: ModelContainer
    @ObservationIgnored private let saveAction: (ModelContext) throws -> Void
    @ObservationIgnored private let now: () -> Date

    init(
        modelContainer: ModelContainer,
        saveAction: @escaping (ModelContext) throws -> Void = { try $0.save() },
        now: @escaping () -> Date = { .now }
    ) {
        self.modelContainer = modelContainer
        self.saveAction = saveAction
        self.now = now
    }

    var today: HabitDay {
        HabitDatePolicy.day(containing: now())
    }

    /// Completed records only. Use recordedEntry for visible grid/editor records.
    func completedEntry(habitID: UUID, day: HabitDay) -> HabitEntrySnapshot? {
        guard let entry = cells[HabitCellKey(habitID: habitID, day: day)], entry.isCompleted else {
            return nil
        }
        return entry
    }

    /// A visible completed or explicitly incomplete record; removals stay blank.
    func recordedEntry(habitID: UUID, day: HabitDay) -> HabitEntrySnapshot? {
        guard let entry = cells[HabitCellKey(habitID: habitID, day: day)],
              entry.isCompleted || entry.isIncomplete else { return nil }
        return entry
    }

    func clearError() {
        lastError = nil
    }

    // MARK: Reading

    func load(window: HabitDayWindow) {
        self.window = window
        refresh()
    }

    func refresh() {
        defer { hasLoaded = true }
        let context = ModelContext(modelContainer)
        do {
            let habits = try context.fetch(FetchDescriptor<PersistedHabit>())
                .map(Self.snapshot)
                .sorted(by: Self.displayOrder)
            var resolved: [HabitCellKey: HabitEntrySnapshot] = [:]
            if let window {
                let firstKey = window.first.key
                let lastKey = window.last.key
                let entries = try context.fetch(FetchDescriptor<PersistedHabitEntry>(
                    predicate: #Predicate { $0.dayKey >= firstKey && $0.dayKey <= lastKey }
                ))
                resolved = HabitEntryResolutionPolicy.resolve(entries.compactMap(Self.snapshot))
            }
            activeHabits = habits.filter { !$0.isArchived }
            archivedHabits = habits.filter(\.isArchived)
            cells = resolved
            if case .loadFailed = lastError { lastError = nil }
        } catch {
            lastError = .loadFailed(error.localizedDescription)
        }
    }

    // MARK: Habits

    @discardableResult
    func createHabit(title: String, colorHex: String? = nil) throws -> HabitSnapshot {
        let title = try Self.validatedTitle(title)
        let timestamp = now()
        var created: PersistedHabit?
        try write { context in
            let habits = try context.fetch(FetchDescriptor<PersistedHabit>())
            let color = colorHex ?? HabitPalette.nextColorHex(
                usedBy: habits.filter { !$0.isArchived }.map(\.colorHex)
            )
            let habit = PersistedHabit(
                title: title,
                colorHex: color,
                sortOrder: Self.nextSortOrder(after: habits),
                createdAt: timestamp,
                updatedAt: timestamp
            )
            context.insert(habit)
            created = habit
        }
        return Self.snapshot(created!)
    }

    func updateHabit(id: UUID, title: String, colorHex: String) throws {
        let title = try Self.validatedTitle(title)
        try write { context in
            for habit in try Self.requiredHabits(id: id, in: context) {
                habit.title = title
                habit.colorHex = colorHex
                habit.updatedAt = now()
            }
        }
    }

    /// Moves active habits the way a List's onMove reports it, then renumbers them.
    func moveHabit(fromOffsets source: IndexSet, toOffset destination: Int) throws {
        var order = activeHabits.map(\.id)
        let moving = source.sorted().map { order[$0] }
        let insertion = destination - source.filter { $0 < destination }.count
        for offset in source.sorted(by: >) { order.remove(at: offset) }
        order.insert(contentsOf: moving, at: insertion)
        try write { context in
            let byID = Dictionary(grouping: try context.fetch(FetchDescriptor<PersistedHabit>()), by: \.id)
            let timestamp = now()
            for (index, id) in order.enumerated() {
                for habit in byID[id] ?? [] where habit.sortOrder != Double(index) {
                    habit.sortOrder = Double(index)
                    habit.updatedAt = timestamp
                }
            }
        }
    }

    /// Archived habits leave the table but keep their history.
    func archiveHabit(id: UUID) throws {
        try write { context in
            for habit in try Self.requiredHabits(id: id, in: context) {
                habit.isArchived = true
                habit.updatedAt = now()
            }
        }
    }

    /// Restored habits return at the end of the table.
    func restoreHabit(id: UUID) throws {
        try write { context in
            let all = try context.fetch(FetchDescriptor<PersistedHabit>())
            let sortOrder = Self.nextSortOrder(after: all.filter { !$0.isArchived })
            for habit in try Self.requiredHabits(id: id, in: context) {
                habit.isArchived = false
                habit.sortOrder = sortOrder
                habit.updatedAt = now()
            }
        }
    }

    // MARK: Check-ins

    /// New check-ins use medium size; switching from incomplete retains details.
    /// Already completed: nothing changes.
    func checkIn(habitID: UUID, day: HabitDay) throws {
        try rejectFuture(day)
        try writeCell(habitID: habitID, day: day) { resolved in
            if resolved?.isCompleted == true { return nil }
            if let resolved, resolved.isIncomplete {
                return (true, false, resolved.dotSize, resolved.note)
            }
            return (true, false, .medium, "")
        }
    }

    func saveEntry(habitID: UUID, day: HabitDay, dotSize: HabitDotSize, note: String, isCompleted: Bool = true) throws {
        try rejectFuture(day)
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        try writeCell(habitID: habitID, day: day) { _ in (isCompleted, !isCompleted, dotSize, note) }
    }

    /// Records a deliberate incomplete day, retaining any existing size and note.
    func markIncomplete(habitID: UUID, day: HabitDay) throws {
        try rejectFuture(day)
        try writeCell(habitID: habitID, day: day) { resolved in
            if let resolved, !resolved.isCompleted && resolved.isIncomplete { return nil }
            return (false, true, resolved?.dotSize ?? .medium, resolved?.note ?? "")
        }
    }

    /// Leaves an empty cell; the record stays so the cancel syncs to other devices.
    func cancelCheckIn(habitID: UUID, day: HabitDay) throws {
        try writeCell(habitID: habitID, day: day, createIfMissing: false) { resolved in
            resolved == nil ? nil : (false, false, .medium, "")
        }
    }

    // MARK: Writing

    private func rejectFuture(_ day: HabitDay) throws {
        if HabitDatePolicy.isFuture(day, today: today) {
            lastError = .futureDay
            throw HabitStoreError.futureDay
        }
    }

    /// Rereads every copy of the cell, then gives all of them the same content
    /// with a version time later than any copy. `change` returns nil for no change.
    private func writeCell(
        habitID: UUID,
        day: HabitDay,
        createIfMissing: Bool = true,
        change: @escaping (HabitEntrySnapshot?) -> (isCompleted: Bool, isIncomplete: Bool, dotSize: HabitDotSize, note: String)?
    ) throws {
        let dayKey = day.key
        try writeIfChanged { context in
            _ = try Self.requiredHabits(id: habitID, in: context)
            let copies = try context.fetch(FetchDescriptor<PersistedHabitEntry>(
                predicate: #Predicate { $0.habitID == habitID && $0.dayKey == dayKey }
            ))
            let resolved = HabitEntryResolutionPolicy.winner(of: copies.compactMap(Self.snapshot))
            guard let content = change(resolved) else { return false }
            let timestamp = HabitEntryResolutionPolicy.nextUpdatedAt(
                now: now(),
                latestKnown: copies.map(\.updatedAt).max()
            )
            if copies.isEmpty {
                guard createIfMissing else { return false }
                context.insert(PersistedHabitEntry(
                    habitID: habitID,
                    dayKey: dayKey,
                    isCompleted: content.isCompleted,
                    isIncomplete: content.isIncomplete,
                    dotSizeRawValue: content.dotSize.rawValue,
                    note: content.note,
                    createdAt: timestamp,
                    updatedAt: timestamp
                ))
            }
            for copy in copies {
                copy.isCompleted = content.isCompleted
                copy.isIncomplete = content.isIncomplete
                copy.dotSizeRawValue = content.dotSize.rawValue
                copy.note = content.note
                copy.updatedAt = timestamp
            }
            return true
        }
    }

    private func write(_ body: (ModelContext) throws -> Void) throws {
        try writeIfChanged { context in
            try body(context)
            return true
        }
    }

    /// Runs `body` in a fresh context and saves it. On failure the context is
    /// discarded, published snapshots stay as they were, and the error is published.
    private func writeIfChanged(_ body: (ModelContext) throws -> Bool) throws {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        do {
            guard try body(context) else { return }
            try saveAction(context)
        } catch let error as HabitStoreError {
            lastError = error
            throw error
        } catch {
            let wrapped = HabitStoreError.saveFailed(error.localizedDescription)
            lastError = wrapped
            throw wrapped
        }
        lastError = nil
        refresh()
    }

    // MARK: Helpers

    private static func validatedTitle(_ title: String) throws -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw HabitStoreError.emptyTitle }
        return trimmed
    }

    private static func requiredHabits(id: UUID, in context: ModelContext) throws -> [PersistedHabit] {
        let habits = try context.fetch(FetchDescriptor<PersistedHabit>(predicate: #Predicate { $0.id == id }))
        guard !habits.isEmpty else { throw HabitStoreError.habitMissing }
        return habits
    }

    private static func nextSortOrder(after habits: [PersistedHabit]) -> Double {
        (habits.map(\.sortOrder).max() ?? -1) + 1
    }

    private static func displayOrder(_ lhs: HabitSnapshot, _ rhs: HabitSnapshot) -> Bool {
        if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func snapshot(_ habit: PersistedHabit) -> HabitSnapshot {
        HabitSnapshot(
            id: habit.id,
            title: habit.title,
            colorHex: habit.colorHex,
            sortOrder: habit.sortOrder,
            isArchived: habit.isArchived,
            createdAt: habit.createdAt,
            updatedAt: habit.updatedAt
        )
    }

    private static func snapshot(_ entry: PersistedHabitEntry) -> HabitEntrySnapshot? {
        HabitEntrySnapshot(
            id: entry.id,
            habitID: entry.habitID,
            dayKey: entry.dayKey,
            isCompleted: entry.isCompleted,
            isIncomplete: entry.isIncomplete,
            dotSizeRawValue: entry.dotSizeRawValue,
            note: entry.note,
            createdAt: entry.createdAt,
            updatedAt: entry.updatedAt
        )
    }
}
