import CoreGraphics
import Foundation

enum TimelineHourLabelLayout {
    static let gutterWidth: CGFloat = 22

    static func gridWidth(in availableWidth: CGFloat, reservingHourLabels: Bool) -> CGFloat {
        guard availableWidth.isFinite else { return 0 }
        return max(0, availableWidth - (reservingHourLabels ? gutterWidth : 0))
    }

    static func frame(for hour: Int, width: CGFloat, hourHeight: CGFloat) -> CGRect? {
        guard (0..<24).contains(hour), width.isFinite, width >= gutterWidth,
              hourHeight.isFinite, hourHeight > 0 else { return nil }
        return CGRect(x: width - gutterWidth + 2, y: CGFloat(hour) * hourHeight - 2, width: 20, height: 18)
    }

    static func text(for hour: Int) -> String? {
        (0..<24).contains(hour) ? String(hour) : nil
    }

    static func visibleGuideWidth(columnFrame: CGRect, calendarWidth: CGFloat) -> CGFloat {
        guard columnFrame.minX.isFinite, columnFrame.width.isFinite, calendarWidth.isFinite else { return 0 }
        return min(max(0, columnFrame.width), max(0, calendarWidth - gutterWidth - columnFrame.minX))
    }

    static func rightmostDayOffset(at weekPosition: Double, trailingInset: Double = 0,
                                   viewportWidth: Double = 1) -> Int? {
        guard weekPosition.isFinite, trailingInset.isFinite, trailingInset >= 0,
              viewportWidth.isFinite, viewportWidth > 0 else { return nil }
        // The right edge at an exact day boundary still belongs to the day
        // just inside the viewport, not the following offscreen column.
        return Int(exactly: floor((weekPosition + 1 - trailingInset / viewportWidth) * 7 - 1e-9))
    }

    static func displayedWeekPosition(pageIndex: Int, pageOriginX: Double, viewportWidth: Double) -> Double? {
        guard pageOriginX.isFinite, viewportWidth.isFinite, viewportWidth > 0 else { return nil }
        return Double(pageIndex) - pageOriginX / viewportWidth
    }

    static func moment(for hour: Int, on day: Date, calendar: Calendar) -> Date? {
        guard (0..<24).contains(hour) else { return nil }
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day,
                             matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
    }
}
