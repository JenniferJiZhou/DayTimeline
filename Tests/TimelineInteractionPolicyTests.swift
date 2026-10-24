import CoreGraphics
import Foundation

@main
enum TimelineInteractionPolicyTests {
    static func main() {
        // Only Friday has a memo. Empty columns must allow interaction with the
        // calendar beneath, while Friday's chip still receives its clicks.
        let heights: [CGFloat] = [38, 38, 38, 38, 68, 38, 38]
        assert(!CircularWeekHeaderHitPolicy.contains(.init(x: 150, y: 50), width: 700, dayHeights: heights, fallbackHeight: 100))
        assert(CircularWeekHeaderHitPolicy.contains(.init(x: 450, y: 50), width: 700, dayHeights: heights, fallbackHeight: 100))
        assert(!CircularWeekHeaderHitPolicy.contains(.init(x: 450, y: 68), width: 700, dayHeights: heights, fallbackHeight: 100))
        assert(CircularWeekHeaderHitPolicy.contains(.init(x: 650, y: 20), width: 700, dayHeights: heights, fallbackHeight: 100))
        assert(!CircularWeekHeaderHitPolicy.contains(.init(x: 700, y: 20), width: 700, dayHeights: heights, fallbackHeight: 100))
        assert(
            TimelineInteractionPolicy.timelineYPosition(16, topInset: 16) == 0
        )
        assert(
            TimelineInteractionPolicy.timelineYPosition(88, topInset: 16) == 72
        )
        assert(
            TimelineInteractionPolicy.timelineYPosition(88, topInset: 0) == 88
        )
        assert(
            TimelineInteractionPolicy.timelineYPosition(8, topInset: 16) == 0
        )

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let wednesday = date(2026, 8, 12, calendar: calendar)
        let sunday = date(2026, 8, 16, calendar: calendar)
        let expectedMonday = date(2026, 8, 10, calendar: calendar)

        assert(
            MondayFirstWeekPolicy.weekStart(
                containing: wednesday,
                calendar: calendar
            ) == expectedMonday
        )
        assert(
            MondayFirstWeekPolicy.weekStart(
                containing: sunday,
                calendar: calendar
            ) == expectedMonday
        )

        let mondayCalendar = MondayFirstWeekPolicy.calendar(from: calendar)
        assert(mondayCalendar.firstWeekday == 2)
        assert(mondayCalendar.minimumDaysInFirstWeek == 4)

        assert(
            WeekDeadlineHeaderLayoutPolicy.presentation(
                completionStates: [],
                isCollapsed: false
            ) == .init(visibleIncompleteCount: 0, showsChevron: false)
        )
        assert(
            WeekDeadlineHeaderLayoutPolicy.presentation(
                completionStates: [false, true, false],
                isCollapsed: false
            ) == .init(visibleIncompleteCount: 2, showsChevron: false)
        )
        assert(
            WeekDeadlineHeaderLayoutPolicy.presentation(
                completionStates: [false, false, false],
                isCollapsed: true
            ) == .init(visibleIncompleteCount: 3, showsChevron: false)
        )
        assert(
            WeekDeadlineHeaderLayoutPolicy.presentation(
                completionStates: [false, false, false, false, true],
                isCollapsed: false
            ) == .init(visibleIncompleteCount: 4, showsChevron: true)
        )
        assert(
            WeekDeadlineHeaderLayoutPolicy.presentation(
                completionStates: [false, false, false, false, true],
                isCollapsed: true
            ) == .init(visibleIncompleteCount: 3, showsChevron: true)
        )

        assert(
            WeekHeaderVerticalDividerPolicy.layout(
                stickyHeaderHeight: 100,
                dayTitleHeaderHeight: 38
            ) == .init(topOffset: 38, height: 62, fadeHeight: 12)
        )
        assert(
            WeekHeaderVerticalDividerPolicy.layout(
                stickyHeaderHeight: 30,
                dayTitleHeaderHeight: 38
            ) == .init(topOffset: 30, height: 0, fadeHeight: 0)
        )

        assert(
            WeekHeaderBandLayoutPolicy.layout(
                dayTitleHeight: 38,
                highImportanceHeight: 30,
                allDayHeight: 24,
                floatingDeadlineHeight: 58
            ) == .init(
                surfaceHeight: 92,
                floatingDeadlineHeight: 58,
                totalHeight: 150
            )
        )
        assert(
            WeekHeaderBandLayoutPolicy.layout(
                dayTitleHeight: -2,
                highImportanceHeight: 0,
                allDayHeight: 0,
                floatingDeadlineHeight: -4
            ) == .init(
                surfaceHeight: 0,
                floatingDeadlineHeight: 0,
                totalHeight: 0
            )
        )
        assert(
            !WeekHeaderBandLayoutPolicy.shouldShowFloatingDeadlineCard(
                visibleRowCount: 0
            )
        )
        assert(
            WeekHeaderBandLayoutPolicy.shouldShowFloatingDeadlineCard(
                visibleRowCount: 1
            )
        )
        let unevenHeaderLayouts: [WeekHeaderBandLayout] = [
            .init(surfaceHeight: 92, floatingDeadlineHeight: 58, totalHeight: 150),
            .init(surfaceHeight: 38, floatingDeadlineHeight: 0, totalHeight: 38),
        ]
        let alignedHeaderLayouts: [WeekHeaderBandLayout] = [
            .init(surfaceHeight: 92, floatingDeadlineHeight: 58, totalHeight: 150),
            .init(surfaceHeight: 92, floatingDeadlineHeight: 58, totalHeight: 150),
        ]
        assert(
            WeekHeaderBandLayoutPolicy.normalizedForSimultaneousDisplay(
                unevenHeaderLayouts
            ) == alignedHeaderLayouts
        )
        assert(
            WeekHeaderBandLayoutPolicy.normalizedForSimultaneousDisplay([]).isEmpty
        )
        let originalRenderKey = CircularWeekPageRenderKey(
            logicalIndex: 2,
            contentToken: 7,
            headerHeight: 92,
            headerSurfaceHeight: 92,
            footerHeight: 42
        )
        let tallerHeaderRenderKey = CircularWeekPageRenderKey(
            logicalIndex: 2,
            contentToken: 7,
            headerHeight: 150,
            headerSurfaceHeight: 92,
            footerHeight: 42
        )
        assert(originalRenderKey != tallerHeaderRenderKey)

        assert(
            WeekHeaderChipLayoutPolicy.height(for: .highImportanceMemo)
                == WeekHeaderChipLayoutPolicy.height(for: .allDayEvent)
        )
        let adjacentFloatingItems: [WeekHeaderFloatingItemCounts] = [
            .init(highImportanceMemoCount: 1, allDayEventCount: 0),
            .init(highImportanceMemoCount: 0, allDayEventCount: 1),
        ]
        assert(
            WeekHeaderFloatingItemLayoutPolicy.maximumRowCount(
                across: adjacentFloatingItems
            ) == 1
        )
        assert(
            WeekHeaderFloatingItemLayoutPolicy.height(
                rowCount: 1,
                rowHeight: 22,
                rowSpacing: 2,
                verticalPadding: 4
            ) == 30
        )

        assert(
            CircularWeekOverlayLayoutPolicy.layout(
                containerHeight: 700,
                headerHeight: 150,
                headerSurfaceHeight: 92,
                footerHeight: 60
            ) == .init(
                headerHeight: 150,
                bodyOriginY: 92,
                bodyHeight: 608,
                footerOriginY: 640,
                footerHeight: 60,
                bodyRevealTop: 58,
                bodyRevealBottom: 60
            ), "The all-day rows below the 92pt title strip and the footer both need scroll room"
        )
        assert(
            CircularWeekOverlayLayoutPolicy.layout(
                containerHeight: 700,
                headerHeight: 150,
                headerSurfaceHeight: 38,
                footerHeight: 60,
                topOverlayInset: 110
            ) == .init(
                headerHeight: 150,
                bodyOriginY: 0,
                bodyHeight: 700,
                footerOriginY: 640,
                footerHeight: 60,
                headerOriginY: 110,
                bodyRevealTop: 112,
                bodyRevealBottom: 60
            ), "The actual calendar must run behind both headers, while the footer stays fixed"
        )
        assert(
            CircularWeekOverlayLayoutPolicy.layout(
                containerHeight: 700,
                headerHeight: 150,
                headerSurfaceHeight: 38,
                footerHeight: 60,
                visibleHeaderHeight: 112
            ).bodyRevealTop == 74,
            "Room above midnight follows the week on screen, not the tallest loaded week"
        )
        assert(
            CircularWeekOverlayLayoutPolicy.layout(
                containerHeight: 700,
                headerHeight: 150,
                headerSurfaceHeight: 38,
                footerHeight: 60,
                visibleHeaderHeight: 38
            ).bodyRevealTop == 0,
            "A week with nothing under its titles needs no extra room"
        )
        assert(CalendarChromeLayoutPolicy.scrollOffset(for: 448, topInset: 148, documentHeight: 1344, viewportHeight: 700) == 300)
        assert(CalendarChromeLayoutPolicy.scrollOffset(for: 0, topInset: 148, documentHeight: 1344, viewportHeight: 700) == -148,
               "Midnight must remain reachable below the overlay")
        assert(
            CircularWeekOverlayLayoutPolicy.layout(
                containerHeight: 40,
                headerHeight: 70,
                headerSurfaceHeight: 50,
                footerHeight: 60
            ) == .init(
                headerHeight: 40,
                bodyOriginY: 40,
                bodyHeight: 0,
                footerOriginY: 40,
                footerHeight: 0
            ), "A header clipped to the container floats over nothing, so no room is added"
        )

        assert(
            DayHeaderLayoutPolicy.controls(includesScreenTime: false) == [
                .dateTitle,
                .calendar,
                .flexibleSpace,
                .viewMode,
                .compare,
                .now,
            ]
        )
        assert(
            DayHeaderLayoutPolicy.controls(includesScreenTime: true) == [
                .dateTitle,
                .calendar,
                .flexibleSpace,
                .viewMode,
                .compare,
                .screenTime,
                .now,
            ]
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
