import Foundation

@main
enum MatrixPlacementPolicyTests {
    static func main() throws {
        let old = DateInterval(start: day(1), end: day(8))
        let sameID = UUID()
        let same = period(sameID, "Edited W1", 7, 14, 0)
        let wider = period(UUID(), "Other", 1, 7, 1)
        assert(
            MatrixPlacementPolicy.destinationPeriod(
                previousPeriodID: sameID,
                previousRange: old,
                candidates: [same, wider]
            )?.id == sameID
        )

        let early = period(UUID(), "Early", 1, 5, 0)
        let late = period(UUID(), "Late", 4, 8, 1)
        assert(
            MatrixPlacementPolicy.destinationPeriod(
                previousPeriodID: UUID(),
                previousRange: old,
                candidates: [late, early]
            )?.id == early.id
        )
        assert(
            MatrixPlacementPolicy.destinationPeriod(
                previousPeriodID: UUID(),
                previousRange: DateInterval(start: day(20), end: day(22)),
                candidates: [early, late]
            ) == nil
        )
        let adjacent = period(UUID(), "Adjacent", 8, 15, 2)
        assert(
            MatrixPlacementPolicy.destinationPeriod(
                previousPeriodID: nil,
                previousRange: old,
                candidates: [adjacent]
            ) == nil
        )

        let categoryID = UUID()
        let firstRow = row(UUID(), categoryID)
        let secondRow = row(UUID(), categoryID)
        let repeatedCategoryRows = [firstRow, secondRow]
        assert(
            MatrixPlacementPolicy.destinationRow(
                previousRowID: firstRow.id,
                categoryID: categoryID,
                candidates: repeatedCategoryRows
            )?.id == firstRow.id,
            "An item already placed in one of several same-category rows must stay in that row"
        )
        assert(
            MatrixPlacementPolicy.destinationRow(
                previousRowID: nil,
                categoryID: categoryID,
                candidates: repeatedCategoryRows
            ) == nil,
            "Automatic placement must remain unresolved when several rows share the category"
        )
        assert(
            MatrixPlacementPolicy.destinationRow(
                previousRowID: nil,
                categoryID: categoryID,
                candidates: [secondRow]
            )?.id == secondRow.id,
            "Automatic placement may use the sole matching category row"
        )

        assert(MatrixSetupLayoutPolicy.horizontalPadding == 28)
        assert(MatrixSetupLayoutPolicy.sheetWidth == 860)
        assert(MatrixSetupLayoutPolicy.sheetHeight == 680)
        assert(MatrixSetupLayoutPolicy.actionBarHeight == 56)
        assert(MatrixSetupLayoutPolicy.formHeight(availableHeight: 680) == 624)
        assert(MatrixSetupLayoutPolicy.formHeight(availableHeight: 40) == 0)

        let originalCategoryID = UUID()
        let replacementCategoryID = UUID()
        var renamedRow = MatrixRowSnapshot(
            id: UUID(),
            matrixID: UUID(),
            name: "ST2132",
            lifeCategoryID: originalCategoryID,
            sortOrder: 0
        )
        var untouchedRow = MatrixRowSnapshot(
            id: UUID(),
            matrixID: renamedRow.matrixID,
            name: "ST2132",
            lifeCategoryID: originalCategoryID,
            sortOrder: 1
        )
        MatrixRowEditingPolicy.applyCategory(
            id: replacementCategoryID,
            defaultName: "DSA2102",
            replacingDefaultNames: ["ST2132", "Study / ST2132"],
            to: &renamedRow
        )
        assert(renamedRow.lifeCategoryID == replacementCategoryID)
        assert(renamedRow.name == "DSA2102")
        assert(untouchedRow.lifeCategoryID == originalCategoryID)
        assert(untouchedRow.name == "ST2132")

        untouchedRow.name = "Exam preparation"
        MatrixRowEditingPolicy.applyCategory(
            id: replacementCategoryID,
            defaultName: "ST3131",
            replacingDefaultNames: ["ST2132", "Study / ST2132"],
            to: &untouchedRow
        )
        assert(untouchedRow.lifeCategoryID == replacementCategoryID)
        assert(
            untouchedRow.name == "Exam preparation",
            "Changing a category must preserve a manually customized row name"
        )

        var staleDefaultRow = MatrixRowSnapshot(
            id: UUID(),
            matrixID: renamedRow.matrixID,
            name: "ST2132",
            lifeCategoryID: UUID(),
            sortOrder: 2
        )
        MatrixRowEditingPolicy.applyCategory(
            id: replacementCategoryID,
            defaultName: "DSA2102",
            allDefaultNames: ["ST2132", "Study / ST2132", "DSA2102"],
            to: &staleDefaultRow
        )
        assert(
            staleDefaultRow.name == "DSA2102",
            "A row still using any known category default must follow the newly selected category"
        )

        let duplicatedRowID = UUID()
        let duplicatedMatrixID = UUID()
        let repairedRows = MatrixRowEditingPolicy.repairDuplicateIDs(in: [
            MatrixRowSnapshot(
                id: duplicatedRowID,
                matrixID: duplicatedMatrixID,
                name: "DSA2102",
                lifeCategoryID: UUID(),
                sortOrder: 0
            ),
            MatrixRowSnapshot(
                id: duplicatedRowID,
                matrixID: duplicatedMatrixID,
                name: "ST2132",
                lifeCategoryID: UUID(),
                sortOrder: 1
            ),
        ])
        assert(repairedRows[0].id == duplicatedRowID)
        assert(repairedRows[1].id != duplicatedRowID)
        assert(Set(repairedRows.map(\.id)).count == repairedRows.count)
        assert(repairedRows.map(\.name) == ["DSA2102", "ST2132"])

        let next = period(UUID(), "Next", 8, 15, 1)
        assert(MatrixPlacementPolicy.periodID(for: day(8), periods: [wider, next]) == next.id)
        assert(
            MatrixPlacementPolicy.decision(
                previousPeriodID: wider.id,
                previousRange: old,
                candidates: [wider, next]
            ) == .placed(wider.id)
        )
    }

    private static func day(_ value: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval(value * 86_400))
    }

    private static func period(
        _ id: UUID,
        _ title: String,
        _ start: Int,
        _ endExclusive: Int,
        _ sortOrder: Int
    ) -> MatrixPeriodSnapshot {
        MatrixPeriodSnapshot(
            id: id,
            title: title,
            startDate: day(start),
            endDateExclusive: day(endExclusive),
            sortOrder: sortOrder
        )
    }

    private static func row(_ id: UUID, _ categoryID: UUID) -> MatrixRowSnapshot {
        MatrixRowSnapshot(
            id: id,
            matrixID: UUID(),
            name: "Row",
            lifeCategoryID: categoryID,
            sortOrder: 0
        )
    }
}
