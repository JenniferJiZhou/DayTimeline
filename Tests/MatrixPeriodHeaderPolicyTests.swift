import Foundation

@main
enum MatrixPeriodHeaderPolicyTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        var failures = 0

        // Catches replacing the custom title with dates, or showing dates by default.
        let customPeriod = period("Reading & revision", 2026, 8, 10, 2026, 8, 17, calendar)
        let hidden = MatrixPeriodHeaderPolicy.presentation(for: customPeriod, calendar: calendar)
        check(hidden.title == "Reading & revision", "Default header keeps the exact custom title", failures: &failures)
        check(hidden.dateRange == nil, "Date ranges are hidden by default", failures: &failures)

        // Catches displaying the exclusive end boundary or rewriting a custom title.
        let visible = MatrixPeriodHeaderPolicy.presentation(
            for: customPeriod,
            showDateRanges: true,
            calendar: calendar
        )
        check(visible.title == "Reading & revision", "Date annotation does not replace the title", failures: &failures)
        check(visible.dateRange == "(8/10–8/16)", "A weekly header displays the inclusive last day", failures: &failures)

        // Every expected date string below is hand-derived from the fixture boundaries.
        let cases: [(String, MatrixPeriodSnapshot, String)] = [
            ("single day", period("Day", 2026, 8, 10, 2026, 8, 11, calendar), "(8/10)"),
            ("month boundary", period("Sprint", 2026, 8, 30, 2026, 9, 6, calendar), "(8/30–9/5)"),
            ("year boundary", period("Winter", 2026, 12, 29, 2027, 1, 5, calendar), "(12/29/2026–1/4/2027)"),
            ("exclusive new year boundary", period("December", 2026, 12, 29, 2027, 1, 1, calendar), "(12/29–12/31)"),
            ("leap day", period("Leap", 2028, 2, 27, 2028, 3, 1, calendar), "(2/27–2/29)"),
        ]
        for (name, period, expected) in cases {
            let actual = MatrixPeriodHeaderPolicy.presentation(
                for: period,
                showDateRanges: true,
                calendar: calendar
            ).dateRange
            check(actual == expected, "\(name): expected \(expected), got \(actual ?? "nil")", failures: &failures)
        }

        var dstCalendar = Calendar(identifier: .gregorian)
        dstCalendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let dstCases: [(String, MatrixPeriodSnapshot, String)] = [
            // Subtracting 86,400 seconds from March 9 midnight incorrectly reaches March 7.
            ("spring DST day", period("Spring", 2026, 3, 8, 2026, 3, 9, dstCalendar), "(3/8)"),
            ("fall DST day", period("Fall", 2026, 11, 1, 2026, 11, 2, dstCalendar), "(11/1)"),
        ]
        for (name, period, expected) in dstCases {
            let actual = MatrixPeriodHeaderPolicy.presentation(
                for: period,
                showDateRanges: true,
                calendar: dstCalendar
            ).dateRange
            check(actual == expected, "\(name): expected \(expected), got \(actual ?? "nil")", failures: &failures)
        }

        if failures > 0 {
            print("Matrix period header policy tests failed: \(failures)")
            exit(1)
        }
        print("Matrix period header policy tests passed: 11 checks")
    }

    private static func period(
        _ title: String,
        _ startYear: Int, _ startMonth: Int, _ startDay: Int,
        _ endYear: Int, _ endMonth: Int, _ endDay: Int,
        _ calendar: Calendar
    ) -> MatrixPeriodSnapshot {
        MatrixPeriodSnapshot(
            id: UUID(),
            title: title,
            startDate: calendar.date(from: DateComponents(year: startYear, month: startMonth, day: startDay))!,
            endDateExclusive: calendar.date(from: DateComponents(year: endYear, month: endMonth, day: endDay))!,
            sortOrder: 0
        )
    }

    private static func check(_ condition: Bool, _ message: String, failures: inout Int) {
        guard !condition else { return }
        failures += 1
        print("FAIL: \(message)")
    }
}
