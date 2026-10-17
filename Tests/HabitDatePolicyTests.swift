import Foundation

@main
enum HabitDatePolicyTests {
    static func main() {
        testKeyRoundTrip()
        testDisplayLabel()
        testAddingDays()
        testTimeZoneMembership()
        testDaylightSaving()
        testWindows()
        testIsFuture()
        testTitles()
        print("HabitDatePolicyTests passed")
    }

    static func d(_ year: Int, _ month: Int, _ day: Int) -> HabitDay {
        HabitDay(year: year, month: month, day: day)
    }

    static func testKeyRoundTrip() {
        for day in [d(2026, 10, 17), d(2026, 1, 5), d(2028, 2, 29)] {
            precondition(HabitDay(key: day.key) == day)
        }
        precondition(d(2026, 10, 17).key == "2026-10-17")
        precondition(d(2026, 1, 5).key == "2026-01-05")
        for invalid in ["2026-02-30", "2026-13-01", "abc", "2027-02-29", "2026-00-10",
                        "2026-10-00", "2026-1-05", "2026-10-17 ", "", "0000-01-01"] {
            precondition(HabitDay(key: invalid) == nil, "accepted \(invalid)")
        }
        // String order of keys equals date order.
        let days = [d(2025, 12, 31), d(2026, 1, 5), d(2026, 10, 17), d(2028, 2, 29)]
        precondition(days.map(\.key).sorted() == days.sorted().map(\.key))
    }

    static func testDisplayLabel() {
        precondition(HabitDatePolicy.displayLabel(d(2026, 10, 17)) == "10.17")
        precondition(HabitDatePolicy.displayLabel(d(2026, 1, 5)) == "1.05")
        precondition(HabitDatePolicy.displayLabel(d(2026, 12, 31)) == "12.31")
    }

    static func testAddingDays() {
        let pairs: [(HabitDay, HabitDay)] = [
            (d(2026, 1, 31), d(2026, 2, 1)),
            (d(2025, 12, 31), d(2026, 1, 1)),
            (d(2028, 2, 28), d(2028, 2, 29)),
            (d(2028, 2, 29), d(2028, 3, 1)),
            (d(2026, 2, 28), d(2026, 3, 1)),
            (d(2100, 2, 28), d(2100, 3, 1)),
            (d(2000, 2, 28), d(2000, 2, 29)),
        ]
        for (day, next) in pairs {
            precondition(HabitDatePolicy.day(day, adding: 1) == next, "\(day.key) + 1")
            precondition(HabitDatePolicy.day(next, adding: -1) == day, "\(next.key) - 1")
        }
    }

    static func testTimeZoneMembership() {
        let instant = ISO8601DateFormatter().date(from: "2026-10-17T16:30:00Z")!
        let singapore = TimeZone(identifier: "Asia/Singapore")!
        let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
        precondition(HabitDatePolicy.day(containing: instant, timeZone: singapore) == d(2026, 10, 18))
        precondition(HabitDatePolicy.day(containing: instant, timeZone: losAngeles) == d(2026, 10, 17))
    }

    static func testDaylightSaving() {
        let newYork = TimeZone(identifier: "America/New_York")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = newYork
        for day in [d(2026, 3, 8), d(2026, 11, 1)] {
            for (hour, minute) in [(0, 30), (12, 0), (23, 30)] {
                let date = calendar.date(from: DateComponents(
                    year: day.year, month: day.month, day: day.day, hour: hour, minute: minute
                ))!
                precondition(
                    HabitDatePolicy.day(containing: date, timeZone: newYork) == day,
                    "\(day.key) \(hour):\(minute)"
                )
            }
        }
        let march = HabitDatePolicy.days(from: d(2026, 3, 1), through: d(2026, 3, 15))
        precondition(march == (1...15).map { d(2026, 3, $0) })
    }

    static func assertContiguous(_ window: HabitDayWindow, count: Int) {
        let days = HabitDatePolicy.days(from: window.first, through: window.last)
        precondition(days.count == count)
        precondition(Set(days).count == count)
        for (earlier, later) in zip(days, days.dropFirst()) {
            precondition(HabitDatePolicy.day(earlier, adding: 1) == later)
        }
    }

    static func testWindows() {
        let today = d(2026, 10, 17)
        let initial = HabitDatePolicy.initialWindow(today: today)
        precondition(initial.first == d(2026, 8, 18))
        precondition(initial.last == d(2026, 11, 16))
        assertContiguous(initial, count: 91)

        let backward = HabitDatePolicy.extendedBackward(initial)
        precondition(backward.first == d(2026, 6, 19))
        precondition(backward.last == initial.last)
        assertContiguous(backward, count: 151)

        let forward = HabitDatePolicy.extendedForward(initial)
        precondition(forward.first == initial.first)
        precondition(forward.last == d(2027, 1, 15))
        assertContiguous(forward, count: 151)

        assertContiguous(HabitDatePolicy.extendedForward(backward), count: 211)
    }

    static func testIsFuture() {
        let today = d(2026, 10, 17)
        precondition(HabitDatePolicy.isFuture(d(2026, 10, 18), today: today))
        precondition(!HabitDatePolicy.isFuture(today, today: today))
        precondition(!HabitDatePolicy.isFuture(d(2026, 10, 16), today: today))
    }

    static func testTitles() {
        precondition(HabitDatePolicy.yearRangeTitle(first: d(2026, 8, 18), last: d(2026, 11, 16)) == "2026")
        precondition(HabitDatePolicy.yearRangeTitle(first: d(2025, 12, 1), last: d(2026, 1, 15)) == "2025 – 2026")
        for identifier in ["en_US", "zh_Hans_CN"] {
            let title = HabitDatePolicy.fullTitle(d(2026, 10, 17), locale: Locale(identifier: identifier))
            precondition(title.contains("2026"), title)
            precondition(title.contains("17"), title)
        }
        let english = HabitDatePolicy.fullTitle(d(2026, 10, 17), locale: Locale(identifier: "en_US"))
        precondition(english.contains("Saturday") && english.contains("October"), english)
    }
}
