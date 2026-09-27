import Foundation

@main
enum MatrixGridProjectionCacheTests {
    static func main() {
        cacheInvalidatesOnlyChangedCells()
        mutationAPIVisitsOnlyChangedEntries()
        interactionPolicyUsesCurrentTimeAndChronology()
        print("Matrix grid projection cache test passed")
    }

    private static func mutationAPIVisitsOnlyChangedEntries() {
        var cache = MatrixCellProjectionCache<String, Int, String>()
        let seed = (0..<400).map {
            MatrixProjectionCacheEntry(id: $0, cell: "\($0 / 20)-\($0 % 20)", value: "Card \($0)")
        }
        _ = cache.reconcile(seed, sortedBy: <)
        let baselineMutationCount = cache.totalMutationCount

        let changed = cache.apply(
            [.upsert(.init(id: 210, cell: "10-10", value: "Updated"))],
            sortedBy: <
        )

        precondition(changed == ["10-10"])
        precondition(cache.totalMutationCount == baselineMutationCount + 1)
        precondition(cache.valuesByCell["10-10"] == ["Updated"])
    }

    private static func cacheInvalidatesOnlyChangedCells() {
        var entries: [MatrixProjectionCacheEntry<String, Int, String>] = []
        for row in 0..<20 {
            for period in 0..<20 {
                let id = row * 20 + period
                entries.append(.init(id: id, cell: "\(row)-\(period)", value: "Card \(id)"))
            }
        }

        var cache = MatrixCellProjectionCache<String, Int, String>()
        let initialInvalidation = cache.reconcile(entries, sortedBy: <)
        precondition(initialInvalidation.count == 400)
        precondition(cache.totalSortCount == 400)
        precondition(cache.valuesByCell["19-19"] == ["Card 399"])

        entries[210].value = "Updated Card"
        let singleCellInvalidation = cache.reconcile(entries, sortedBy: <)
        precondition(singleCellInvalidation == ["10-10"])
        precondition(cache.totalSortCount == 401)
        precondition(cache.valuesByCell["10-10"] == ["Updated Card"])

        let noOpInvalidation = cache.reconcile(entries, sortedBy: <)
        precondition(noOpInvalidation.isEmpty)
        precondition(cache.totalSortCount == 401)

        entries[210].cell = "10-11"
        let moveInvalidation = cache.reconcile(entries, sortedBy: <)
        precondition(moveInvalidation == Set(["10-10", "10-11"]))
        precondition(cache.totalSortCount == 403)
        precondition(cache.valuesByCell["10-10"] == nil)
        precondition(cache.valuesByCell["10-11"] == ["Card 211", "Updated Card"])
    }

    private static func interactionPolicyUsesCurrentTimeAndChronology() {
        let current = period(id: 1, title: "Current", start: 7, end: 14, order: 5)
        let chronologicalNext = period(id: 2, title: "Chronological next", start: 14, end: 21, order: 9)
        let later = period(id: 3, title: "Later", start: 21, end: 28, order: 1)
        let earlierButDisplayedLater = period(id: 4, title: "Earlier", start: 0, end: 7, order: 10)
        let periods = [later, current, earlierButDisplayedLater, chronologicalNext]

        precondition(
            MatrixGridInteractionPolicy.currentPeriodID(now: day(10), periods: periods) == current.id
        )
        precondition(
            MatrixGridInteractionPolicy.currentPeriodID(now: day(14), periods: periods) == chronologicalNext.id
        )
        precondition(
            MatrixGridInteractionPolicy.laterPeriods(after: current.id, periods: periods).map(\.id)
                == [chronologicalNext.id, later.id]
        )

        let rowID = id(20)
        var expanded = Set<UUID>()
        expanded = MatrixGridInteractionPolicy.toggling(rowID: rowID, in: expanded)
        precondition(expanded == [rowID])
        expanded = MatrixGridInteractionPolicy.toggling(rowID: rowID, in: expanded)
        precondition(expanded.isEmpty)
    }

    private static func period(
        id value: Int,
        title: String,
        start: Int,
        end: Int,
        order: Int
    ) -> MatrixPeriodSnapshot {
        MatrixPeriodSnapshot(
            id: id(value),
            title: title,
            startDate: day(start),
            endDateExclusive: day(end),
            sortOrder: order
        )
    }

    private static func day(_ value: Int) -> Date {
        Date(timeIntervalSince1970: 1_893_456_000 + TimeInterval(value * 86_400))
    }

    private static func id(_ value: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
    }
}
