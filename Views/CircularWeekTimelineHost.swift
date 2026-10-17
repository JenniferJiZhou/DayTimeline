import SwiftUI

struct CircularWeekVerticalRequest: Equatable, Identifiable {
    let id = UUID()
    var offset: CGFloat
    var animated: Bool

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct CircularWeekPageBands: Identifiable {
    let logicalIndex: Int
    let header: AnyView
    let body: AnyView
    let footer: AnyView
    let headerHeight: CGFloat
    var headerSurfaceHeight: CGFloat? = nil
    var headerHitHeights: [CGFloat] = []
    let bodyHeight: CGFloat
    let footerHeight: CGFloat
    var contentToken: Int = 0

    var id: Int { logicalIndex }
}

struct CircularWeekTimelineCallbacks {
    var onHorizontalIntent: (HorizontalWeekDirection) -> Void
    var onPositionChanged: (CGFloat) -> Void
    var onSettled: (CGFloat) -> Void
    var onVerticalOffsetChanged: (CGFloat) -> Void

    static let none = CircularWeekTimelineCallbacks(
        onHorizontalIntent: { _ in },
        onPositionChanged: { _ in },
        onSettled: { _ in },
        onVerticalOffsetChanged: { _ in }
    )
}

struct CircularWeekTimelineHost: View {
    var pages: [CircularWeekPageBands]
    var initialPosition: CGFloat
    var verticalRequest: CircularWeekVerticalRequest?
    var contentVersion: Int
    var isSessionDragging: Bool = false
    var topOverlayInset: CGFloat? = nil
    var callbacks: CircularWeekTimelineCallbacks
    #if os(macOS)
    var hourLabelConfiguration: MacWeekHourLabelConfiguration? = nil

    func macRightHourLabels(weekZeroStart: Date, calendar: Calendar,
                            background: AppBackgroundChoice,
                            temporalBackground: TimelineTemporalBackgroundChoice) -> Self {
        var copy = self
        copy.hourLabelConfiguration = MacWeekHourLabelConfiguration(weekZeroStart: weekZeroStart,
            calendar: calendar, background: background, temporalBackground: temporalBackground)
        return copy
    }
    #endif

    var body: some View {
        #if os(macOS)
        PlatformCircularWeekTimelineHost(
            pages: pages,
            initialPosition: initialPosition,
            verticalRequest: verticalRequest,
            contentVersion: contentVersion,
            isSessionDragging: isSessionDragging,
            callbacks: callbacks,
            hourLabelConfiguration: hourLabelConfiguration,
            topOverlayInset: topOverlayInset
        )
        #else
        PlatformCircularWeekTimelineHost(
            pages: pages,
            initialPosition: initialPosition,
            verticalRequest: verticalRequest,
            contentVersion: contentVersion,
            isSessionDragging: isSessionDragging,
            callbacks: callbacks
        )
        #endif
    }
}
