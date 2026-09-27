import Foundation

enum MatrixPlacementDecision: Hashable, Sendable {
    case placed(UUID)
    case needsPlacement(MatrixNeedsPlacementReason)
}

enum MatrixPlacementPolicy {
    static func destinationRow(
        previousRowID: UUID?,
        categoryID: UUID,
        candidates: [MatrixRowSnapshot]
    ) -> MatrixRowSnapshot? {
        if let previousRowID,
           let sameRow = candidates.first(where: {
               $0.id == previousRowID && $0.lifeCategoryID == categoryID
           }) {
            return sameRow
        }

        let matchingRows = candidates.filter { $0.lifeCategoryID == categoryID }
        guard matchingRows.count == 1 else {
            return nil
        }
        return matchingRows[0]
    }

    static func destinationPeriod(
        previousPeriodID: UUID?,
        previousRange: DateInterval,
        candidates: [MatrixPeriodSnapshot]
    ) -> MatrixPeriodSnapshot? {
        if let previousPeriodID,
           let same = candidates.first(where: { $0.id == previousPeriodID }),
           overlapDuration(previousRange, same) > 0 {
            return same
        }

        return candidates
            .map { ($0, overlapDuration(previousRange, $0)) }
            .filter { $0.1 > 0 }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 {
                    return lhs.1 > rhs.1
                }
                if lhs.0.startDate != rhs.0.startDate {
                    return lhs.0.startDate < rhs.0.startDate
                }
                return lhs.0.id.uuidString < rhs.0.id.uuidString
            }
            .first?.0
    }

    static func periodID(for date: Date, periods: [MatrixPeriodSnapshot]) -> UUID? {
        MatrixPeriodPolicy.period(containing: date, in: periods)?.id
    }

    static func decision(
        previousPeriodID: UUID?,
        previousRange: DateInterval,
        candidates: [MatrixPeriodSnapshot]
    ) -> MatrixPlacementDecision {
        guard let period = destinationPeriod(
            previousPeriodID: previousPeriodID,
            previousRange: previousRange,
            candidates: candidates
        ) else {
            return .needsPlacement(.noOverlappingPeriod)
        }
        return .placed(period.id)
    }

    private static func overlapDuration(
        _ previousRange: DateInterval,
        _ candidate: MatrixPeriodSnapshot
    ) -> TimeInterval {
        let overlapStart = max(previousRange.start, candidate.startDate)
        let overlapEnd = min(previousRange.end, candidate.endDateExclusive)
        return max(0, overlapEnd.timeIntervalSince(overlapStart))
    }
}

enum MatrixRowEditingPolicy {
    static func applyCategory(
        id categoryID: UUID,
        defaultName: String,
        replacingDefaultNames: Set<String>,
        to row: inout MatrixRowSnapshot
    ) {
        let currentName = normalized(row.name)
        let replaceableNames = Set(replacingDefaultNames.map(normalized))

        row.lifeCategoryID = categoryID
        if currentName.isEmpty || replaceableNames.contains(currentName) {
            row.name = defaultName
        }
    }

    static func applyCategory(
        id categoryID: UUID,
        defaultName: String,
        allDefaultNames: Set<String>,
        to row: inout MatrixRowSnapshot
    ) {
        applyCategory(
            id: categoryID,
            defaultName: defaultName,
            replacingDefaultNames: allDefaultNames,
            to: &row
        )
    }

    static func repairDuplicateIDs(
        in rows: [MatrixRowSnapshot]
    ) -> [MatrixRowSnapshot] {
        var usedIDs = Set<UUID>()

        return rows.map { row in
            var repaired = row
            while usedIDs.contains(repaired.id) {
                repaired.id = UUID()
            }
            usedIDs.insert(repaired.id)
            return repaired
        }
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum MatrixSetupLayoutPolicy {
    static let horizontalPadding: CGFloat = 28
    static let sheetWidth: CGFloat = 860
    static let sheetHeight: CGFloat = 680
    static let actionBarHeight: CGFloat = 56

    static func formHeight(availableHeight: CGFloat) -> CGFloat {
        max(0, availableHeight - actionBarHeight)
    }
}
