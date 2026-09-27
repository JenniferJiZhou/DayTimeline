import Foundation

@main
enum MatrixPeriodPolicyTests {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = date(2026, 8, 10, calendar)
        let end = date(2026, 8, 31, calendar)

        let weeks = try MatrixPeriodPolicy.generate(
            start: start,
            endExclusive: end,
            mode: .weekly,
            calendar: calendar
        )
        assert(weeks.count == 3)
        assert(weeks.map(\.title) == ["Week 1", "Week 2", "Week 3"])
        assert(weeks[0].startDate == start)
        assert(weeks[0].endDateExclusive == date(2026, 8, 17, calendar))
        assert(weeks[2].endDateExclusive == end)

        let fiveDay = try MatrixPeriodPolicy.generate(
            start: start,
            endExclusive: date(2026, 8, 22, calendar),
            mode: .fixedDays(5),
            calendar: calendar
        )
        assert(fiveDay.map(\.title) == ["Period 1", "Period 2", "Period 3"])
        assert(fiveDay.map { calendar.dateComponents([.day], from: $0.startDate, to: $0.endDateExclusive).day! } == [5, 5, 2])
        assert(fiveDay[2].startDate == date(2026, 8, 20, calendar))
        assert(fiveDay[2].endDateExclusive == date(2026, 8, 22, calendar))

        var titledWeeks = weeks
        titledWeeks[0].title = "Orientation"
        titledWeeks[1].title = "Field Work"
        let extendedWeeks = try MatrixPeriodPolicy.generate(
            start: start,
            endExclusive: date(2026, 9, 7, calendar),
            mode: .weekly,
            calendar: calendar
        )
        let stabilizedWeeks = MatrixPeriodPolicy.stabilizedGeneratedPeriods(
            extendedWeeks,
            using: titledWeeks
        )
        assert(stabilizedWeeks[0].id == titledWeeks[0].id)
        assert(stabilizedWeeks[0].title == "Orientation")
        assert(stabilizedWeeks[1].id == titledWeeks[1].id)
        assert(stabilizedWeeks[1].title == "Field Work")
        assert(stabilizedWeeks[3].title == "Week 4")

        var titledFixed = fiveDay
        titledFixed[1].title = "Sprint"
        let stabilizedFixed = MatrixPeriodPolicy.stabilizedGeneratedPeriods(
            fiveDay,
            using: titledFixed
        )
        assert(stabilizedFixed[1].id == titledFixed[1].id)
        assert(stabilizedFixed[1].title == "Sprint")

        let originalDefaultWeeks = try MatrixPeriodPolicy.generate(
            start: start,
            endExclusive: date(2026, 9, 7, calendar),
            mode: .weekly,
            calendar: calendar
        )
        let shiftedDefaultWeeks = try MatrixPeriodPolicy.generate(
            start: date(2026, 8, 31, calendar),
            endExclusive: date(2026, 9, 28, calendar),
            mode: .weekly,
            calendar: calendar
        )
        let renumberedWeeks = MatrixPeriodPolicy.stabilizedGeneratedPeriods(
            shiftedDefaultWeeks,
            using: originalDefaultWeeks
        )
        assert(
            renumberedWeeks.map(\.title) == ["Week 1", "Week 2", "Week 3", "Week 4"],
            "Moving the Matrix range must not preserve stale automatic week numbers"
        )
        assert(
            renumberedWeeks[0].id == originalDefaultWeeks[3].id,
            "An exact date match must keep its stable ID even when its automatic title is renumbered"
        )

        var customShiftedWeeks = originalDefaultWeeks
        customShiftedWeeks[3].title = "Recess Week"
        let preservedCustomTitle = MatrixPeriodPolicy.stabilizedGeneratedPeriods(
            shiftedDefaultWeeks,
            using: customShiftedWeeks
        )
        assert(
            preservedCustomTitle[0].title == "Recess Week",
            "A genuinely customized period title must survive a range change"
        )

        let custom = [
            MatrixPeriodSnapshot(id: UUID(), title: "A", startDate: start, endDateExclusive: date(2026, 8, 15, calendar), sortOrder: 0),
            MatrixPeriodSnapshot(id: UUID(), title: "B", startDate: date(2026, 8, 20, calendar), endDateExclusive: end, sortOrder: 1),
        ]
        try MatrixPeriodPolicy.validate(custom)
        assert(MatrixPeriodPolicy.period(containing: date(2026, 8, 16, calendar), in: custom) == nil)
        assert(MatrixPeriodPolicy.period(containing: date(2026, 8, 15, calendar), in: custom) == nil)
        assert(MatrixPeriodPolicy.period(containing: date(2026, 8, 20, calendar), in: custom)?.title == "B")

        let adjacent = [
            MatrixPeriodSnapshot(id: UUID(), title: "First", startDate: start, endDateExclusive: date(2026, 8, 15, calendar), sortOrder: 0),
            MatrixPeriodSnapshot(id: UUID(), title: "Second", startDate: date(2026, 8, 15, calendar), endDateExclusive: date(2026, 8, 20, calendar), sortOrder: 1),
        ]
        assert(MatrixPeriodPolicy.period(containing: date(2026, 8, 15, calendar), in: adjacent)?.title == "Second")

        let overlapping = custom + [
            MatrixPeriodSnapshot(id: UUID(), title: "C", startDate: date(2026, 8, 14, calendar), endDateExclusive: date(2026, 8, 21, calendar), sortOrder: 2),
        ]
        do {
            try MatrixPeriodPolicy.validate(overlapping)
            assertionFailure("Overlapping periods must fail validation")
        } catch MatrixConfigurationError.overlappingPeriods {
        }
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
}
