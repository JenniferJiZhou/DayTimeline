import Foundation

/// One Gregorian calendar day, independent of time zone.
struct HabitDay: Hashable, Comparable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Accepts only real dates in `yyyy-MM-dd` form.
    init?(key: String) {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              year >= 1, (1...12).contains(month), day >= 1,
              day <= HabitDatePolicy.numberOfDays(inMonth: month, year: year)
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// Zero-padded `yyyy-MM-dd`; sorting keys as strings sorts them by date.
    var key: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func < (lhs: HabitDay, rhs: HabitDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

struct HabitDayWindow: Hashable {
    let first: HabitDay
    let last: HabitDay
}

enum HabitDatePolicy {
    static let initialDaysBefore = 60
    static let initialDaysAfter = 30
    static let extensionDays = 60

    /// Day arithmetic runs on a fixed UTC Gregorian calendar so it never
    /// sees daylight-saving transitions.
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func day(containing date: Date, timeZone: TimeZone = .current) -> HabitDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return HabitDay(year: components.year!, month: components.month!, day: components.day!)
    }

    static func day(_ day: HabitDay, adding days: Int) -> HabitDay {
        let shifted = utcCalendar.date(byAdding: .day, value: days, to: utcDate(day))!
        return Self.day(containing: shifted, timeZone: utcCalendar.timeZone)
    }

    static func days(from first: HabitDay, through last: HabitDay) -> [HabitDay] {
        guard first <= last else { return [] }
        var result: [HabitDay] = []
        var current = first
        while current <= last {
            result.append(current)
            current = day(current, adding: 1)
        }
        return result
    }

    /// Month without padding, day padded: "10.17", "1.05".
    static func displayLabel(_ day: HabitDay) -> String {
        String(format: "%d.%02d", day.month, day.day)
    }

    /// Full date with year and weekday, for accessibility and the editor.
    static func fullTitle(_ day: HabitDay, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = utcCalendar
        formatter.timeZone = utcCalendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("yyyyMMMMdEEEE")
        return formatter.string(from: utcDate(day))
    }

    static func yearRangeTitle(first: HabitDay, last: HabitDay) -> String {
        guard first.year != last.year else { return String(first.year) }
        return "\(first.year) – \(last.year)"
    }

    /// Only days after today are in the future; today and the past can be checked in.
    static func isFuture(_ day: HabitDay, today: HabitDay) -> Bool {
        day > today
    }

    static func initialWindow(today: HabitDay) -> HabitDayWindow {
        HabitDayWindow(
            first: day(today, adding: -initialDaysBefore),
            last: day(today, adding: initialDaysAfter)
        )
    }

    static func extendedBackward(_ window: HabitDayWindow) -> HabitDayWindow {
        HabitDayWindow(first: day(window.first, adding: -extensionDays), last: window.last)
    }

    static func extendedForward(_ window: HabitDayWindow) -> HabitDayWindow {
        HabitDayWindow(first: window.first, last: day(window.last, adding: extensionDays))
    }

    static func numberOfDays(inMonth month: Int, year: Int) -> Int {
        switch month {
        case 2:
            let isLeap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return isLeap ? 29 : 28
        case 4, 6, 9, 11:
            return 30
        default:
            return 31
        }
    }

    private static func utcDate(_ day: HabitDay) -> Date {
        utcCalendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
    }
}
