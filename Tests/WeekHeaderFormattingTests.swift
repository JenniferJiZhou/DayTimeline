import Foundation

@main
enum WeekHeaderFormattingTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let locale = Locale(identifier: "en_US")

        let august31 = date(2026, 8, 31, calendar: calendar)
        let september1 = date(2026, 9, 1, calendar: calendar)
        let september6 = date(2026, 9, 6, calendar: calendar)
        let september12 = date(2026, 9, 12, calendar: calendar)

        assert(
            DateFormatting.weekMonthTitle(
                from: september1,
                through: september6,
                calendar: calendar,
                locale: locale
            ) == "September"
        )
        assert(
            DateFormatting.weekMonthTitle(
                from: august31,
                through: september6,
                calendar: calendar,
                locale: locale
            ) == "August – September"
        )
        assert(
            DateFormatting.dayNumberTitle(
                september12,
                calendar: calendar,
                locale: locale
            ) == "12"
        )
    }

    private static func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        calendar: Calendar
    ) -> Date {
        calendar.date(
            from: DateComponents(year: year, month: month, day: day)
        )!
    }
}
