import Foundation

@main
enum MatrixRolloverPolicyTests {
    static func main() {
        let expired = period("Expired", 1, 8, 0)
        let current = period("Current", 8, 15, 1)
        let future = period("Future", 15, 22, 2)
        let now = day(10)
        let planned = item(status: .planned, periodID: expired.id, placement: expired)
        let catchUp = item(status: .catchUp, periodID: expired.id, placement: expired)
        let completed = item(status: .completed, periodID: expired.id, placement: expired)
        let futureItem = item(status: .planned, periodID: future.id, placement: future)

        let commands = MatrixRolloverPolicy.commands(
            items: [planned, catchUp, completed, futureItem],
            periods: [expired, current, future],
            existingIdempotencyKeys: [],
            now: now
        )
        assert(commands.count == 2)
        assert(commands.contains(.rollover(itemID: planned.id, sourcePeriodID: expired.id, targetPeriodID: current.id, resultingStatus: .catchUp, idempotencyKey: MatrixRolloverPolicy.idempotencyKey(itemID: planned.id, sourcePeriodID: expired.id, targetPeriodID: current.id, targetPeriodStart: current.startDate))))
        assert(commands.contains(.rollover(itemID: catchUp.id, sourcePeriodID: expired.id, targetPeriodID: current.id, resultingStatus: .catchUp, idempotencyKey: MatrixRolloverPolicy.idempotencyKey(itemID: catchUp.id, sourcePeriodID: expired.id, targetPeriodID: current.id, targetPeriodStart: current.startDate))))

        let plannedKey = MatrixRolloverPolicy.idempotencyKey(
            itemID: planned.id,
            sourcePeriodID: expired.id,
            targetPeriodID: current.id,
            targetPeriodStart: current.startDate
        )
        let suppressed = MatrixRolloverPolicy.commands(
            items: [planned, catchUp],
            periods: [expired, current],
            existingIdempotencyKeys: [plannedKey],
            now: now
        )
        assert(suppressed.count == 1)
        assert(suppressed.first?.itemID == catchUp.id)

        let gapCommands = MatrixRolloverPolicy.commands(
            items: [planned],
            periods: [expired, future],
            existingIdempotencyKeys: [],
            now: now
        )
        assert(gapCommands == [.needsPlacement(itemID: planned.id, reason: .noCurrentPeriod)])
    }

    private static func day(_ value: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval(value * 86_400))
    }

    private static func period(_ title: String, _ start: Int, _ endExclusive: Int, _ sortOrder: Int) -> MatrixPeriodSnapshot {
        MatrixPeriodSnapshot(
            id: UUID(),
            title: title,
            startDate: day(start),
            endDateExclusive: day(endExclusive),
            sortOrder: sortOrder
        )
    }

    private static func item(
        status: MatrixItemStatus,
        periodID: UUID,
        placement: MatrixPeriodSnapshot
    ) -> MatrixItemSnapshot {
        MatrixItemSnapshot(
            id: UUID(),
            matrixID: UUID(),
            rowID: UUID(),
            lifeCategoryID: UUID(),
            currentPeriodID: periodID,
            originalPeriodID: periodID,
            placementStartDate: placement.startDate,
            placementEndDateExclusive: placement.endDateExclusive,
            title: "Item",
            note: "",
            status: status,
            source: .manual,
            needsPlacementReason: nil,
            completedAt: nil,
            sortOrder: 0,
            createdAt: day(1),
            updatedAt: day(1)
        )
    }
}
