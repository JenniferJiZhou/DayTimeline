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
    var callbacks: CircularWeekTimelineCallbacks

    var body: some View {
        PlatformCircularWeekTimelineHost(
            pages: pages,
            initialPosition: initialPosition,
            verticalRequest: verticalRequest,
            contentVersion: contentVersion,
            callbacks: callbacks
        )
    }
}
