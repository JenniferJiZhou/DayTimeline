import CoreGraphics
import Foundation

enum TimelineInteractionPolicy {
    static func timelineYPosition(
        _ yPosition: CGFloat,
        topInset: CGFloat
    ) -> CGFloat {
        max(yPosition - topInset, 0)
    }
}

enum MondayFirstWeekPolicy {
    static func calendar(from calendar: Calendar) -> Calendar {
        var resolvedCalendar = calendar
        resolvedCalendar.firstWeekday = 2
        resolvedCalendar.minimumDaysInFirstWeek = 4
        return resolvedCalendar
    }

    static func weekStart(
        containing date: Date,
        calendar: Calendar
    ) -> Date {
        let mondayCalendar = self.calendar(from: calendar)
        let intervalStart = mondayCalendar.dateInterval(
            of: .weekOfYear,
            for: date
        )?.start ?? mondayCalendar.startOfDay(for: date)
        return mondayCalendar.startOfDay(for: intervalStart)
    }
}

struct WeekDeadlineHeaderPresentation: Equatable {
    var visibleIncompleteCount: Int
    var showsChevron: Bool

    var visibleRowCount: Int {
        visibleIncompleteCount + (showsChevron ? 1 : 0)
    }
}

enum WeekDeadlineHeaderLayoutPolicy {
    static let collapsedLimit = 3

    static func presentation(
        completionStates: [Bool],
        isCollapsed: Bool
    ) -> WeekDeadlineHeaderPresentation {
        let incompleteCount = completionStates.filter { !$0 }.count
        let showsChevron = incompleteCount > collapsedLimit
        let visibleCount = showsChevron && isCollapsed
            ? collapsedLimit
            : incompleteCount
        return WeekDeadlineHeaderPresentation(
            visibleIncompleteCount: visibleCount,
            showsChevron: showsChevron
        )
    }
}

struct WeekHeaderVerticalDividerLayout: Equatable {
    var topOffset: CGFloat
    var height: CGFloat
    var fadeHeight: CGFloat
}

enum WeekHeaderVerticalDividerPolicy {
    static func layout(
        stickyHeaderHeight: CGFloat,
        dayTitleHeaderHeight: CGFloat
    ) -> WeekHeaderVerticalDividerLayout {
        let clampedTop = min(
            max(dayTitleHeaderHeight, 0),
            max(stickyHeaderHeight, 0)
        )
        let height = max(stickyHeaderHeight - clampedTop, 0)
        return WeekHeaderVerticalDividerLayout(
            topOffset: clampedTop,
            height: height,
            fadeHeight: min(12, height)
        )
    }
}

struct WeekHeaderBandLayout: Equatable {
    var surfaceHeight: CGFloat
    var floatingDeadlineHeight: CGFloat
    var totalHeight: CGFloat
}

enum WeekHeaderBandLayoutPolicy {
    static func shouldShowFloatingDeadlineCard(visibleRowCount: Int) -> Bool {
        visibleRowCount > 0
    }

    static func layout(
        dayTitleHeight: CGFloat,
        highImportanceHeight: CGFloat,
        allDayHeight: CGFloat,
        floatingDeadlineHeight: CGFloat
    ) -> WeekHeaderBandLayout {
        let surfaceHeight = max(dayTitleHeight, 0)
            + max(highImportanceHeight, 0)
            + max(allDayHeight, 0)
        let deadlineHeight = max(floatingDeadlineHeight, 0)
        return WeekHeaderBandLayout(
            surfaceHeight: surfaceHeight,
            floatingDeadlineHeight: deadlineHeight,
            totalHeight: surfaceHeight + deadlineHeight
        )
    }

    static func normalizedForSimultaneousDisplay(
        _ layouts: [WeekHeaderBandLayout]
    ) -> [WeekHeaderBandLayout] {
        guard !layouts.isEmpty else { return [] }
        let commonSurfaceHeight = layouts.map(\.surfaceHeight).max() ?? 0
        let commonDeadlineHeight = layouts.map(\.floatingDeadlineHeight).max() ?? 0
        let commonLayout = WeekHeaderBandLayout(
            surfaceHeight: commonSurfaceHeight,
            floatingDeadlineHeight: commonDeadlineHeight,
            totalHeight: commonSurfaceHeight + commonDeadlineHeight
        )
        return Array(repeating: commonLayout, count: layouts.count)
    }
}

enum WeekHeaderChipKind {
    case highImportanceMemo
    case allDayEvent
}

enum WeekHeaderChipLayoutPolicy {
    static func height(for kind: WeekHeaderChipKind) -> CGFloat {
        switch kind {
        case .highImportanceMemo, .allDayEvent:
            return 22
        }
    }
}

struct WeekHeaderFloatingItemCounts {
    var highImportanceMemoCount: Int
    var allDayEventCount: Int

    var total: Int {
        max(highImportanceMemoCount, 0) + max(allDayEventCount, 0)
    }
}

enum WeekHeaderFloatingItemLayoutPolicy {
    static func maximumRowCount(
        across counts: [WeekHeaderFloatingItemCounts]
    ) -> Int {
        counts.map(\.total).max() ?? 0
    }

    static func height(
        rowCount: Int,
        rowHeight: CGFloat,
        rowSpacing: CGFloat,
        verticalPadding: CGFloat
    ) -> CGFloat {
        guard rowCount > 0 else { return 0 }
        return CGFloat(rowCount) * rowHeight
            + CGFloat(max(rowCount - 1, 0)) * rowSpacing
            + max(verticalPadding, 0) * 2
    }
}

struct CircularWeekPageRenderKey: Equatable {
    var logicalIndex: Int
    var contentToken: Int
    var headerHeight: CGFloat
    var headerSurfaceHeight: CGFloat?
    var footerHeight: CGFloat
}

enum CircularWeekHeaderHitPolicy {
    static func contains(_ point: CGPoint, width: CGFloat, dayHeights: [CGFloat], fallbackHeight: CGFloat) -> Bool {
        guard width > 0, point.x >= 0, point.x < width, point.y >= 0 else { return false }
        guard !dayHeights.isEmpty else { return point.y < fallbackHeight }
        let column = min(Int(point.x / width * CGFloat(dayHeights.count)), dayHeights.count - 1)
        return point.y < dayHeights[column]
    }
}

struct CircularWeekOverlayLayout: Equatable {
    var headerHeight: CGFloat
    var bodyOriginY: CGFloat
    var bodyHeight: CGFloat
    var footerOriginY: CGFloat
    var footerHeight: CGFloat
    var headerOriginY: CGFloat = 0
    /// Scroll room matching the header rows and footer that float over the body.
    var bodyRevealTop: CGFloat = 0
    var bodyRevealBottom: CGFloat = 0
}

enum CalendarChromeLayoutPolicy {
    static func scrollOffset(for offset: CGFloat, topInset: CGFloat, documentHeight: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        let inset = max(topInset, 0)
        return min(max(offset - inset, -inset), max(documentHeight - viewportHeight, -inset))
    }
}

enum CircularWeekOverlayLayoutPolicy {
    static func layout(
        containerHeight: CGFloat,
        headerHeight: CGFloat,
        headerSurfaceHeight: CGFloat,
        footerHeight: CGFloat,
        topOverlayInset: CGFloat? = nil,
        visibleHeaderHeight: CGFloat? = nil
    ) -> CircularWeekOverlayLayout {
        let container = max(containerHeight, 0)
        let headerOrigin = min(max(topOverlayInset ?? 0, 0), container)
        let surface = topOverlayInset == nil ? min(max(headerSurfaceHeight, 0), container) : 0
        let resolvedHeader = min(max(headerHeight, 0), max(container - headerOrigin, 0))
        let availableOverlayHeight = max(container - surface, 0)
        let resolvedFooter = min(max(footerHeight, 0), availableOverlayHeight)
        let surfaceHeight = min(max(headerSurfaceHeight, 0), container)

        return CircularWeekOverlayLayout(
            headerHeight: resolvedHeader,
            bodyOriginY: surface,
            bodyHeight: availableOverlayHeight,
            footerOriginY: container - resolvedFooter,
            footerHeight: resolvedFooter,
            headerOriginY: headerOrigin,
            // The shared header is sized for every loaded week; only the
            // week on screen decides how far its first hour must clear.
            bodyRevealTop: max(min(visibleHeaderHeight ?? resolvedHeader, resolvedHeader) - surfaceHeight, 0),
            bodyRevealBottom: resolvedFooter
        )
    }
}

enum DayHeaderControlRole: Hashable {
    case dateTitle
    case calendar
    case flexibleSpace
    case viewMode
    case compare
    case screenTime
    case now
}

enum DayHeaderLayoutPolicy {
    static func controls(includesScreenTime: Bool) -> [DayHeaderControlRole] {
        var controls: [DayHeaderControlRole] = [
            .dateTitle,
            .calendar,
            .flexibleSpace,
            .viewMode,
            .compare,
        ]
        if includesScreenTime {
            controls.append(.screenTime)
        }
        controls.append(.now)
        return controls
    }
}

/// Extra scroll room at one end of the timeline so its first or last slot can
/// scroll clear of a floating panel instead of springing back beneath it.
enum TimelineOverlayRevealPolicy {
    /// `overlayExtent` is how far the panel reaches in from the scroll edge,
    /// `contentPadding` the timeline's own padding at that edge, and `gap` the
    /// space left between the end slot and the panel.
    static func inset(overlayExtent: CGFloat, contentPadding: CGFloat, gap: CGFloat) -> CGFloat {
        guard overlayExtent > 0 else { return 0 }
        return max(0, (overlayExtent + gap - contentPadding).rounded(.up))
    }
}

struct TimelineLayout {
    static let hourHeight: CGFloat = 72
    static let hoursPerDay = 24
    static let minutesPerDay = hoursPerDay * 60
    static let totalHeight = CGFloat(hoursPerDay) * hourHeight

    struct BlockFrame {
        let y: CGFloat
        let height: CGFloat
    }

    static func dateForTimelineYPosition(
        _ yPosition: CGFloat,
        on day: Date,
        calendar: Calendar = .current
    ) -> Date {
        let minutes = minutesSinceStartOfDay(forTimelineYPosition: yPosition)
        let startOfDay = calendar.startOfDay(for: day)
        return calendar.date(byAdding: .minute, value: minutes, to: startOfDay) ?? startOfDay
    }

    static func entryStartTime(
        forTimelineYPosition yPosition: CGFloat,
        on day: Date,
        calendar: Calendar = .current
    ) -> Date {
        let tappedDate = dateForTimelineYPosition(yPosition, on: day, calendar: calendar)
        return clampedEntryStartTime(tappedDate, on: day, calendar: calendar)
    }

    static func clampedEntryStartTime(
        _ date: Date,
        on day: Date,
        calendar: Calendar = .current
    ) -> Date {
        let snappedDate = snappedToNearest15Minutes(date, on: day, calendar: calendar)

        guard let dayInterval = calendar.dateInterval(of: .day, for: day),
              let latestStart = calendar.date(byAdding: .minute, value: -15, to: dayInterval.end)
        else {
            return snappedDate
        }

        return min(max(snappedDate, dayInterval.start), latestStart)
    }

    static func minutesSinceStartOfDay(forTimelineYPosition yPosition: CGFloat) -> Int {
        let clampedY = min(max(yPosition, 0), totalHeight)
        let rawMinutes = clampedY / hourHeight * 60
        return min(max(Int(rawMinutes.rounded()), 0), minutesPerDay)
    }

    static func snappedToNearest15Minutes(
        _ date: Date,
        on day: Date,
        calendar: Calendar = .current
    ) -> Date {
        let startOfDay = calendar.startOfDay(for: day)
        let minute = calendar.dateComponents([.minute], from: startOfDay, to: date).minute ?? 0
        let snappedMinute = Int((Double(minute) / 15).rounded()) * 15
        let clampedMinute = min(max(snappedMinute, 0), minutesPerDay)
        return calendar.date(byAdding: .minute, value: clampedMinute, to: startOfDay) ?? startOfDay
    }

    static func defaultEndTime(
        for startTime: Date,
        on day: Date,
        calendar: Calendar = .current
    ) -> Date {
        let proposedEnd = calendar.date(byAdding: .hour, value: 1, to: startTime) ?? startTime
        return clampedToDisplayedDay(proposedEnd, on: day, calendar: calendar)
    }

    static func clampedToDisplayedDay(
        _ date: Date,
        on day: Date,
        calendar: Calendar = .current
    ) -> Date {
        guard let dayInterval = calendar.dateInterval(of: .day, for: day) else {
            return date
        }

        return min(max(date, dayInterval.start), dayInterval.end)
    }

    static func yPosition(
        for date: Date,
        on day: Date,
        calendar: Calendar = .current
    ) -> CGFloat {
        let startOfDay = calendar.startOfDay(for: day)
        guard let dayInterval = calendar.dateInterval(of: .day, for: day) else {
            return 0
        }

        if date <= startOfDay {
            return 0
        }

        if date >= dayInterval.end {
            return totalHeight
        }

        let components = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minutes = CGFloat(components.hour ?? 0) * 60
            + CGFloat(components.minute ?? 0)
            + CGFloat(components.second ?? 0) / 60
        return minutes / 60 * hourHeight
    }

    static func blockFrame(
        startTime: Date,
        endTime: Date,
        on day: Date,
        calendar: Calendar = .current
    ) -> BlockFrame? {
        guard endTime > startTime,
              let dayInterval = calendar.dateInterval(of: .day, for: day)
        else {
            return nil
        }

        let visibleStart = max(startTime, dayInterval.start)
        let visibleEnd = min(endTime, dayInterval.end)
        guard visibleEnd > visibleStart else {
            return nil
        }

        let y = yPosition(for: visibleStart, on: day, calendar: calendar)
        let endY = yPosition(for: visibleEnd, on: day, calendar: calendar)
        return BlockFrame(y: y, height: endY - y)
    }
}
