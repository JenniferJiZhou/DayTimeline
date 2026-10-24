import Foundation

@main
enum SessionTimeRangeFormattingTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let locale = Locale(identifier: "en_GB")

        func label(_ start: Date, _ end: Date, using calendar: Calendar = calendar) -> String {
            DateFormatting.sessionTimeRange(from: start, to: end, calendar: calendar, locale: locale)
        }

        assert(label(date(2026, 10, 24, 9, 0, calendar), date(2026, 10, 24, 10, 15, calendar)) == "9:00 - 10:15")
        // The same full range is shown on either side of midnight, not 00:00 - 08:20.
        assert(label(date(2026, 10, 23, 23, 40, calendar), date(2026, 10, 24, 8, 20, calendar)) == "23:40 - 8:20")
        assert(label(date(2026, 10, 31, 23, 40, calendar), date(2026, 11, 1, 8, 20, calendar)) == "23:40 - 8:20")
        assert(label(date(2026, 12, 31, 23, 40, calendar), date(2027, 1, 1, 8, 20, calendar)) == "23:40 - 8:20")

        assert(label(date(2026, 10, 22, 23, 40, calendar), date(2026, 10, 24, 0, 10, calendar)) == "22 Oct 23:40 - 24 Oct 0:10")
        assert(label(date(2026, 12, 30, 23, 40, calendar), date(2027, 1, 1, 8, 20, calendar)) == "30 Dec 2026 23:40 - 1 Jan 2027 8:20")

        var dstCalendar = calendar
        dstCalendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        // Calendar days, not rounded 24-hour durations: this is only 23.5 hours.
        let springStart = date(2026, 3, 7, 23, 40, dstCalendar)
        let springEnd = date(2026, 3, 9, 0, 10, dstCalendar)
        assert(springEnd.timeIntervalSince(springStart) < 24 * 3600)
        assert(label(springStart, springEnd, using: dstCalendar) == "7 Mar 23:40 - 9 Mar 0:10")
        // A 25-hour interval can still be just the next calendar day.
        let autumnStart = date(2026, 10, 31, 23, 0, dstCalendar)
        let autumnEnd = date(2026, 11, 1, 23, 0, dstCalendar)
        assert(autumnEnd.timeIntervalSince(autumnStart) == 25 * 3600)
        assert(label(autumnStart, autumnEnd, using: dstCalendar) == "23:00 - 23:00")

        // Locale and calendar time zone are respected instead of the test machine's defaults.
        let usLabel = DateFormatting.sessionTimeRange(
            from: date(2026, 10, 22, 23, 40, calendar),
            to: date(2026, 10, 24, 8, 20, calendar),
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        assert(usLabel.contains("Oct 22") && usLabel.contains("Oct 24"))
        assert(usLabel.contains("11:40") && usLabel.contains("8:20"))
        assert(usLabel.contains("PM") && usLabel.contains("AM"))
        print("SessionTimeRangeFormattingTests passed")
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}
