import Foundation

enum MatrixRolloverCommand: Hashable, Sendable {
    case rollover(
        itemID: UUID,
        sourcePeriodID: UUID,
        targetPeriodID: UUID,
        resultingStatus: MatrixItemStatus,
        idempotencyKey: String
    )
    case needsPlacement(itemID: UUID, reason: MatrixNeedsPlacementReason)

    var itemID: UUID {
        switch self {
        case let .rollover(itemID, _, _, _, _), let .needsPlacement(itemID, _):
            itemID
        }
    }
}

enum MatrixRolloverPolicy {
    static func commands(
        items: [MatrixItemSnapshot],
        periods: [MatrixPeriodSnapshot],
        existingIdempotencyKeys: Set<String>,
        now: Date
    ) -> [MatrixRolloverCommand] {
        let periodsByID = periods.reduce(into: [UUID: MatrixPeriodSnapshot]()) { result, period in
            result[period.id] = result[period.id] ?? period
        }
        let currentPeriod = MatrixPeriodPolicy.period(containing: now, in: periods)

        return items.compactMap { item in
            guard item.status == .planned || item.status == .catchUp else {
                return nil
            }
            guard let sourcePeriodID = item.currentPeriodID else {
                return .needsPlacement(itemID: item.id, reason: .missingPeriod)
            }
            guard let sourcePeriod = periodsByID[sourcePeriodID] else {
                return .needsPlacement(itemID: item.id, reason: .missingPeriod)
            }
            guard sourcePeriod.endDateExclusive <= now else {
                return nil
            }
            guard let currentPeriod else {
                return .needsPlacement(itemID: item.id, reason: .noCurrentPeriod)
            }

            let key = idempotencyKey(
                itemID: item.id,
                sourcePeriodID: sourcePeriodID,
                targetPeriodID: currentPeriod.id,
                targetPeriodStart: currentPeriod.startDate
            )
            guard !existingIdempotencyKeys.contains(key) else {
                return nil
            }
            return .rollover(
                itemID: item.id,
                sourcePeriodID: sourcePeriodID,
                targetPeriodID: currentPeriod.id,
                resultingStatus: .catchUp,
                idempotencyKey: key
            )
        }
    }

    static func idempotencyKey(
        itemID: UUID,
        sourcePeriodID: UUID,
        targetPeriodID: UUID,
        targetPeriodStart: Date
    ) -> String {
        let timestamp = String(
            format: "%.6f",
            locale: Locale(identifier: "en_US_POSIX"),
            targetPeriodStart.timeIntervalSince1970
        )
        return "matrix-rollover|\(itemID.uuidString.lowercased())|\(sourcePeriodID.uuidString.lowercased())|\(targetPeriodID.uuidString.lowercased())|\(timestamp)"
    }
}

enum MatrixBoundaryRefreshPolicy {
    static func nextBoundary(
        after now: Date,
        periods: [MatrixPeriodSnapshot]
    ) -> Date? {
        periods.lazy
            .flatMap { [$0.startDate, $0.endDateExclusive] }
            .filter { $0 > now }
            .min()
    }

    static func delayUntilNextBoundary(
        now: Date,
        periods: [MatrixPeriodSnapshot]
    ) -> TimeInterval? {
        nextBoundary(after: now, periods: periods)?
            .timeIntervalSince(now)
    }
}
