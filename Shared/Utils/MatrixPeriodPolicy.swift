import Foundation

enum MatrixPeriodPolicy {
    static func generate(
        start: Date,
        endExclusive: Date,
        mode: MatrixPeriodGenerationMode,
        calendar: Calendar
    ) throws -> [MatrixPeriodSnapshot] {
        let normalizedStart = calendar.startOfDay(for: start)
        let normalizedEndExclusive = calendar.startOfDay(for: endExclusive)

        guard normalizedEndExclusive > normalizedStart else {
            throw MatrixConfigurationError.invalidDateRange
        }

        let daysPerPeriod: Int
        let titlePrefix: String
        switch mode {
        case .weekly:
            daysPerPeriod = 7
            titlePrefix = "Week"
        case let .fixedDays(days):
            guard days >= 1 else {
                throw MatrixConfigurationError.invalidPeriodLength
            }
            daysPerPeriod = days
            titlePrefix = "Period"
        case .custom:
            return []
        }

        var periods: [MatrixPeriodSnapshot] = []
        var periodStart = normalizedStart
        var sortOrder = 0

        while periodStart < normalizedEndExclusive {
            let proposedEnd = calendar.date(byAdding: .day, value: daysPerPeriod, to: periodStart)!
            let periodEndExclusive = min(proposedEnd, normalizedEndExclusive)
            periods.append(
                MatrixPeriodSnapshot(
                    id: UUID(),
                    title: "\(titlePrefix) \(sortOrder + 1)",
                    startDate: periodStart,
                    endDateExclusive: periodEndExclusive,
                    sortOrder: sortOrder
                )
            )
            periodStart = periodEndExclusive
            sortOrder += 1
        }

        return periods
    }

    static func validate(_ periods: [MatrixPeriodSnapshot]) throws {
        for period in periods {
            guard period.endDateExclusive > period.startDate else {
                throw MatrixConfigurationError.invalidDateRange
            }
        }

        let sortedPeriods = periods.sorted {
            if $0.startDate == $1.startDate {
                return $0.endDateExclusive < $1.endDateExclusive
            }
            return $0.startDate < $1.startDate
        }

        for (index, period) in sortedPeriods.enumerated() where index > 0 {
            let previous = sortedPeriods[index - 1]
            if period.startDate < previous.endDateExclusive {
                throw MatrixConfigurationError.overlappingPeriods
            }
        }
    }

    static func stabilizedGeneratedPeriods(
        _ generatedPeriods: [MatrixPeriodSnapshot],
        using existingPeriods: [MatrixPeriodSnapshot]
    ) -> [MatrixPeriodSnapshot] {
        let orderedExisting = existingPeriods.sorted(by: periodComesBefore)
        var assignedExisting = [Int: MatrixPeriodSnapshot]()
        var reservedIDs = Set<UUID>()

        for (generatedIndex, generated) in generatedPeriods.enumerated() {
            guard let exactMatch = orderedExisting.first(where: {
                !reservedIDs.contains($0.id)
                    && $0.startDate == generated.startDate
                    && $0.endDateExclusive == generated.endDateExclusive
            }) else {
                continue
            }
            assignedExisting[generatedIndex] = exactMatch
            reservedIDs.insert(exactMatch.id)
        }

        return generatedPeriods.enumerated().map { index, generated in
            var stabilized = generated
            if let exactMatch = assignedExisting[index] {
                stabilized.id = exactMatch.id
                if !isAutomaticGeneratedTitle(exactMatch.title) {
                    stabilized.title = exactMatch.title
                }
                return stabilized
            }

            let fallback = orderedExisting.enumerated()
                .filter { !reservedIDs.contains($0.element.id) }
                .sorted { lhs, rhs in
                    let lhsOverlap = overlapDuration(lhs.element, generated)
                    let rhsOverlap = overlapDuration(rhs.element, generated)
                    if lhsOverlap != rhsOverlap {
                        return lhsOverlap > rhsOverlap
                    }
                    let lhsDistance = abs(lhs.offset - index)
                    let rhsDistance = abs(rhs.offset - index)
                    if lhsDistance != rhsDistance {
                        return lhsDistance < rhsDistance
                    }
                    return periodComesBefore(lhs.element, rhs.element)
                }
                .first
            if let fallback, overlapDuration(fallback.element, generated) > 0 {
                stabilized.id = fallback.element.id
                if !isAutomaticGeneratedTitle(fallback.element.title) {
                    stabilized.title = fallback.element.title
                }
                reservedIDs.insert(fallback.element.id)
            }
            return stabilized
        }
    }

    private static func isAutomaticGeneratedTitle(_ title: String) -> Bool {
        let parts = title.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 2,
              parts[0] == "Week" || parts[0] == "Period",
              Int(parts[1]) != nil
        else {
            return false
        }
        return true
    }

    static func period(
        containing date: Date,
        in periods: [MatrixPeriodSnapshot]
    ) -> MatrixPeriodSnapshot? {
        periods.first { period in
            period.startDate <= date && date < period.endDateExclusive
        }
    }

    private static func overlapDuration(
        _ lhs: MatrixPeriodSnapshot,
        _ rhs: MatrixPeriodSnapshot
    ) -> TimeInterval {
        let start = max(lhs.startDate, rhs.startDate)
        let endExclusive = min(lhs.endDateExclusive, rhs.endDateExclusive)
        return max(0, endExclusive.timeIntervalSince(start))
    }

    private static func periodComesBefore(
        _ lhs: MatrixPeriodSnapshot,
        _ rhs: MatrixPeriodSnapshot
    ) -> Bool {
        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }
        if lhs.startDate != rhs.startDate {
            return lhs.startDate < rhs.startDate
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}
