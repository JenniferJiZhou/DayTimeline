import Foundation

@main
enum MatrixBoundaryRefreshPolicyTests {
    static func main() {
        let periods = [
            period(id: 1, start: 0, end: 7),
            period(id: 2, start: 7, end: 14),
            period(id: 3, start: 18, end: 21),
        ]

        precondition(
            MatrixBoundaryRefreshPolicy.nextBoundary(after: day(8), periods: periods) == day(14)
        )
        precondition(
            MatrixBoundaryRefreshPolicy.nextBoundary(after: day(14), periods: periods) == day(18)
        )
        precondition(
            MatrixBoundaryRefreshPolicy.nextBoundary(after: day(16), periods: periods) == day(18)
        )
        precondition(
            MatrixBoundaryRefreshPolicy.nextBoundary(after: day(21), periods: periods) == nil
        )
        precondition(
            MatrixBoundaryRefreshPolicy.delayUntilNextBoundary(
                now: day(8),
                periods: periods
            ) == 6 * 86_400
        )
        precondition(
            MatrixBoundaryRefreshPolicy.delayUntilNextBoundary(
                now: day(21),
                periods: periods
            ) == nil
        )

        print("Matrix boundary refresh policy test passed")
    }

    private static func period(id value: Int, start: Int, end: Int) -> MatrixPeriodSnapshot {
        MatrixPeriodSnapshot(
            id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!,
            title: "P\(value)",
            startDate: day(start),
            endDateExclusive: day(end),
            sortOrder: value
        )
    }

    private static func day(_ value: Int) -> Date {
        Date(timeIntervalSince1970: 1_893_456_000 + TimeInterval(value * 86_400))
    }
}
