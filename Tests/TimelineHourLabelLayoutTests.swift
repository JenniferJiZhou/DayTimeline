import CoreGraphics
import Foundation

@main
enum TimelineHourLabelLayoutTests {
    static func main() {
        // The number belongs below the hour line in the right-hand margin,
        // outside the event grid rather than over the final session column.
        precondition(TimelineHourLabelLayout.gridWidth(in: 1000, reservingHourLabels: true) == 978)
        precondition(TimelineHourLabelLayout.gridWidth(in: 420, reservingHourLabels: true) == 398)
        precondition(TimelineHourLabelLayout.gridWidth(in: 420, reservingHourLabels: false) == 420)
        precondition(TimelineHourLabelLayout.gridWidth(in: 20, reservingHourLabels: true) == 0)
        precondition(TimelineHourLabelLayout.gridWidth(in: .infinity, reservingHourLabels: true) == 0)
        precondition(TimelineHourLabelLayout.frame(for: 16, width: 1000, hourHeight: 72)
                     == CGRect(x: 980, y: 1150, width: 20, height: 18))
        precondition(TimelineHourLabelLayout.frame(for: 16, width: 700, hourHeight: 56)
                     == CGRect(x: 680, y: 894, width: 20, height: 18))
        precondition(TimelineHourLabelLayout.frame(for: 16, width: 22, hourHeight: 56)
                     == CGRect(x: 2, y: 894, width: 20, height: 18))
        precondition(TimelineHourLabelLayout.frame(for: 0, width: 700, hourHeight: 56)?.minY == -2)
        precondition(TimelineHourLabelLayout.frame(for: 24, width: 700, hourHeight: 56) == nil)
        precondition(TimelineHourLabelLayout.frame(for: 9, width: 20, hourHeight: 56) == nil)
        precondition(TimelineHourLabelLayout.frame(for: 9, width: 700, hourHeight: 0) == nil)
        precondition(TimelineHourLabelLayout.frame(for: 9, width: .infinity, hourHeight: 56) == nil)
        precondition(TimelineHourLabelLayout.text(for: 0) == "0")
        precondition(TimelineHourLabelLayout.text(for: 9) == "9")
        precondition(TimelineHourLabelLayout.text(for: 16) == "16")
        precondition(TimelineHourLabelLayout.text(for: -1) == nil)

        // During a cross-week swipe, use the day under the viewport's right
        // edge to choose the existing counterpart text color.
        for (position, offset) in [(0.0, 6), (0.5, 10), (1.0, 13), (-0.5, 3), (-1.0, -1),
                                   (1.0 / 7.0, 7), (-1.0 / 7.0, 5), (0.001, 7), (-0.001, 6)] {
            precondition(TimelineHourLabelLayout.rightmostDayOffset(at: position) == offset)
        }
        precondition(TimelineHourLabelLayout.rightmostDayOffset(at: .nan) == nil)
        precondition(TimelineHourLabelLayout.rightmostDayOffset(at: 1.0 / 676.0,
            trailingInset: 2, viewportWidth: 676) == 6,
            "A one-point sliver beyond the trimmed edge must not change the margin to the next day")
        precondition(TimelineHourLabelLayout.rightmostDayOffset(at: 1.0 / 676.0) == 7)
        precondition(TimelineHourLabelLayout.rightmostDayOffset(at: 0, trailingInset: 2, viewportWidth: 0) == nil)
        precondition(TimelineHourLabelLayout.displayedWeekPosition(pageIndex: 0, pageOriginX: -210, viewportWidth: 700) == 0.3)
        precondition(TimelineHourLabelLayout.displayedWeekPosition(pageIndex: -1, pageOriginX: -700, viewportWidth: 700) == 0)
        precondition(TimelineHourLabelLayout.displayedWeekPosition(pageIndex: 0, pageOriginX: 0, viewportWidth: 0) == nil)
        // An animated snap must derive the margin's day from the moving page,
        // not the already-selected destination. Samples use a 670pt grid.
        for (origin, dayOffset) in [(0.0, -1), (-67.0, 0), (-335.0, 3), (-670.0, 6)] {
            let displayed = TimelineHourLabelLayout.displayedWeekPosition(pageIndex: -1,
                pageOriginX: origin, viewportWidth: 670)!
            precondition(TimelineHourLabelLayout.rightmostDayOffset(at: displayed) == dayOffset)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        for components in [DateComponents(year: 2026, month: 3, day: 8),
                           DateComponents(year: 2026, month: 11, day: 1)] {
            let day = calendar.date(from: components)!
            let moment = TimelineHourLabelLayout.moment(for: 9, on: day, calendar: calendar)!
            precondition(calendar.component(.hour, from: moment) == 9)
            precondition(calendar.component(.minute, from: moment) == 0)
            precondition(calendar.isDate(moment, inSameDayAs: day))
        }
        print("PASS: right-edge hour numbers, below-line placement, compact text, cross-week day resolution, and DST")
    }
}
