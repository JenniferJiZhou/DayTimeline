import Foundation

@main
enum HabitEntryResolutionTests {
    static let habitA = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    static let habitB = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000002")!
    static let day = HabitDay(year: 2026, month: 10, day: 17)
    static let base = Date(timeIntervalSince1970: 1_792_000_000)

    static func main() {
        testNewerCompletedWins()
        testCancelVersusCompleted()
        testTieBreaksAndOrderIndependence()
        testCellsAreIndependent()
        testInvalidDayKey()
        testNextUpdatedAt()
        testDotSize()
        testHasNote()
        print("HabitEntryResolutionTests passed")
    }

    static func entry(
        _ idSuffix: Int,
        habit: UUID = habitA,
        day: HabitDay = day,
        completed: Bool = true,
        size: HabitDotSize = .medium,
        note: String = "",
        created: TimeInterval = 0,
        updated: TimeInterval = 0
    ) -> HabitEntrySnapshot {
        HabitEntrySnapshot(
            id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", idSuffix))!,
            habitID: habit,
            day: day,
            isCompleted: completed,
            dotSize: size,
            note: note,
            createdAt: base.addingTimeInterval(created),
            updatedAt: base.addingTimeInterval(updated)
        )
    }

    static func cell(_ habit: UUID = habitA, _ day: HabitDay = day) -> HabitCellKey {
        HabitCellKey(habitID: habit, day: day)
    }

    static func permutations<T>(_ items: [T]) -> [[T]] {
        guard items.count > 1 else { return [items] }
        return items.indices.flatMap { index -> [[T]] in
            var rest = items
            let head = rest.remove(at: index)
            return permutations(rest).map { [head] + $0 }
        }
    }

    static func testNewerCompletedWins() {
        let older = entry(1, size: .small, updated: 10)
        let newer = entry(2, size: .large, updated: 20)
        precondition(HabitEntryResolutionPolicy.winner(of: [older, newer]) == newer)
        precondition(HabitEntryResolutionPolicy.winner(of: [newer, older]) == newer)
        precondition(HabitEntryResolutionPolicy.winner(of: []) == nil)
        precondition(HabitEntryResolutionPolicy.resolve([older, newer])[cell()]?.dotSize == .large)
    }

    static func testCancelVersusCompleted() {
        let completed = entry(1, completed: true, updated: 10)
        let laterCancel = entry(2, completed: false, updated: 20)
        let cancelWins = HabitEntryResolutionPolicy.resolve([completed, laterCancel])[cell()]
        precondition(cancelWins?.isCompleted == false, "newer cancel must leave the cell empty")

        let earlierCancel = entry(3, completed: false, updated: 5)
        let completedWins = HabitEntryResolutionPolicy.resolve([earlierCancel, completed])[cell()]
        precondition(completedWins?.isCompleted == true)
        precondition(completedWins?.id == completed.id)
    }

    static func testTieBreaksAndOrderIndependence() {
        // Same updatedAt: later createdAt wins.
        let earlyCreated = entry(1, created: 1, updated: 10)
        let lateCreated = entry(2, created: 2, updated: 10)
        precondition(HabitEntryResolutionPolicy.winner(of: [lateCreated, earlyCreated]) == lateCreated)

        // Same updatedAt and createdAt: larger id string wins.
        let lowID = entry(3, created: 5, updated: 30)
        let midID = entry(4, created: 5, updated: 30)
        let highID = entry(9, created: 5, updated: 30)
        let olderCompleted = entry(7, created: 0, updated: 29)
        let all = [lowID, highID, midID, olderCompleted, earlyCreated, lateCreated]
        for order in permutations(all) {
            precondition(HabitEntryResolutionPolicy.winner(of: order) == highID)
            precondition(HabitEntryResolutionPolicy.resolve(order) == [cell(): highID])
        }
    }

    static func testCellsAreIndependent() {
        let nextDay = HabitDatePolicy.day(day, adding: 1)
        let aToday = entry(1, habit: habitA, updated: 10)
        let aTodayCancel = entry(2, habit: habitA, completed: false, updated: 50)
        let bToday = entry(3, habit: habitB, updated: 1)
        let aTomorrow = entry(4, habit: habitA, day: nextDay, updated: 1)
        let resolved = HabitEntryResolutionPolicy.resolve([aToday, aTodayCancel, bToday, aTomorrow])
        precondition(resolved.count == 3)
        precondition(resolved[cell(habitA, day)] == aTodayCancel)
        precondition(resolved[cell(habitB, day)] == bToday)
        precondition(resolved[cell(habitA, nextDay)] == aTomorrow)
        precondition(aToday.cellKey == cell(habitA, day))
    }

    static func testInvalidDayKey() {
        func stored(_ key: String) -> HabitEntrySnapshot? {
            HabitEntrySnapshot(
                id: UUID(), habitID: habitA, dayKey: key, isCompleted: true,
                dotSizeRawValue: "large", note: "", createdAt: base, updatedAt: base
            )
        }
        for key in ["2026-02-30", "2026-13-01", "abc", ""] {
            precondition(stored(key) == nil, key)
        }
        let valid = stored("2026-10-17")
        precondition(valid?.day == day)
        precondition(valid?.dotSize == .large)
    }

    static func testNextUpdatedAt() {
        let now = base
        // Clock behind the newest known copy: still strictly later.
        let ahead = now.addingTimeInterval(120)
        let next = HabitEntryResolutionPolicy.nextUpdatedAt(now: now, latestKnown: ahead)
        precondition(next > ahead)
        precondition(abs(next.timeIntervalSince(ahead) - 0.001) < 0.0001)
        // Equal times also move forward.
        precondition(HabitEntryResolutionPolicy.nextUpdatedAt(now: now, latestKnown: now) > now)
        // Normal case: now is already later.
        let past = now.addingTimeInterval(-60)
        precondition(HabitEntryResolutionPolicy.nextUpdatedAt(now: now, latestKnown: past) == now)
        precondition(HabitEntryResolutionPolicy.nextUpdatedAt(now: now, latestKnown: nil) == now)

        // A local rewrite stamped this way beats every known copy.
        let known = [entry(1, updated: 120), entry(2, completed: false, updated: 90)]
        let latest = known.map(\.updatedAt).max()
        var rewrite = entry(3, completed: true, updated: 0)
        rewrite.updatedAt = HabitEntryResolutionPolicy.nextUpdatedAt(now: now, latestKnown: latest)
        precondition(HabitEntryResolutionPolicy.winner(of: known + [rewrite]) == rewrite)
    }

    static func testDotSize() {
        precondition(HabitDotSize.allCases.map(\.diameter) == [8, 14, 20])
        precondition(HabitDotSize(storedValue: "small") == .small)
        precondition(HabitDotSize(storedValue: "large") == .large)
        for unknown in ["", "huge", "Medium", "LARGE"] {
            precondition(HabitDotSize(storedValue: unknown) == .medium, unknown)
        }
    }

    static func testHasNote() {
        precondition(!entry(1, note: "").hasNote)
        precondition(!entry(1, note: "  \n\t \r\n").hasNote)
        precondition(entry(1, note: " ran 5 km \n").hasNote)
    }
}
