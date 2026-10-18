import CoreGraphics
import Foundation

@main enum TimelineHourGuideClipTests {
    static func main() {
        // The grid stops at x678 in a 700pt calendar, independent of which
        // day is passing underneath the fixed 22pt number area.
        for (x, width, calendarWidth, expected): (CGFloat, CGFloat, CGFloat, CGFloat) in [
            (600, 100, 700, 78), (550, 100, 700, 100),
            (650, 100, 700, 28), (677, 100, 700, 1),
            (678, 100, 700, 0), (690, 100, 700, 0),
            (-50, 100, 700, 100), (300, 100, 420, 98),
            (0, 100, 20, 0), (0, 100, .infinity, 0)
        ] {
            let actual = TimelineHourLabelLayout.visibleGuideWidth(
                columnFrame: CGRect(x: x, y: 0, width: width, height: 1344), calendarWidth: calendarWidth)
            precondition(actual == expected,
                "Hour guides must stop at the old number margin, not extend beneath the digits: x=\(x), actual=\(actual), expected=\(expected)")
        }
        print("PASS: fixed hour-guide endpoint across partial-day/week swipes and resize")
    }
}
