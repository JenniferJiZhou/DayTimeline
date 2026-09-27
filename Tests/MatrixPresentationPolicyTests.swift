import Foundation

@main
enum MatrixPresentationPolicyTests {
    static func main() {
        assert(MatrixPresentationPolicy.completedHideDelay == 10)
        assert(MatrixPresentationPolicy.isNormallyVisible(status: .planned))
        assert(MatrixPresentationPolicy.isNormallyVisible(status: .catchUp))
        assert(!MatrixPresentationPolicy.isNormallyVisible(status: .completed))
        assert(!MatrixPresentationPolicy.isNormallyVisible(status: .skipped))

        let completed = item(status: .completed, sortOrder: 0)
        let plannedItem = item(status: .planned, sortOrder: 1)
        assert(MatrixPresentationPolicy.visibleItems([completed, plannedItem]) == [plannedItem])

        let twoDeadlines = [
            card(kind: .deadline, sortOrder: 2, day: 2),
            card(kind: .deadline, sortOrder: 1, day: 1),
        ]
        let twoCatchUp = [
            card(kind: .catchUp, sortOrder: 2, day: 2),
            card(kind: .catchUp, sortOrder: 1, day: 1),
        ]
        let twoPlanned = [
            card(kind: .planned, sortOrder: 2, day: 2),
            card(kind: .planned, sortOrder: 1, day: 1),
        ]
        let ordered = MatrixPresentationPolicy.orderedCards(
            deadlines: twoDeadlines,
            catchUp: twoCatchUp,
            planned: twoPlanned
        )
        assert(ordered.map(\.kind) == [.deadline, .deadline, .catchUp, .catchUp, .planned, .planned])
        assert(ordered[0].sortOrder == 1)

        let collapsed = MatrixPresentationPolicy.collapsedCards(
            deadlines: twoDeadlines,
            catchUp: twoCatchUp,
            planned: twoPlanned,
            limit: 4
        )
        assert(collapsed.visible.map(\.kind) == [.deadline, .deadline, .catchUp, .catchUp])
        assert(collapsed.hiddenCount == 2)
    }

    private static func item(status: MatrixItemStatus, sortOrder: Double) -> MatrixItemSnapshot {
        MatrixItemSnapshot(
            id: UUID(),
            matrixID: UUID(),
            rowID: UUID(),
            lifeCategoryID: UUID(),
            currentPeriodID: UUID(),
            originalPeriodID: UUID(),
            placementStartDate: day(1),
            placementEndDateExclusive: day(2),
            title: "Item",
            note: "",
            status: status,
            source: .manual,
            needsPlacementReason: nil,
            completedAt: nil,
            sortOrder: sortOrder,
            createdAt: day(1),
            updatedAt: day(1)
        )
    }

    private static func card(kind: MatrixCardKind, sortOrder: Double, day: Int) -> MatrixCardDescriptor {
        MatrixCardDescriptor(id: UUID(), kind: kind, sortOrder: sortOrder, date: self.day(day))
    }

    private static func day(_ value: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval(value * 86_400))
    }
}
