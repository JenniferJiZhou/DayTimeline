import SwiftUI

/// Adapts the existing week renderer into the three independently hosted bands
/// used by the circular native container. Scrolling belongs to the container,
/// so each band here is deliberately plain, fixed-size SwiftUI content.
enum WeekTimelinePageBands {
    static func make<Header: View, Body: View, Footer: View>(
        logicalIndex: Int,
        headerHeight: CGFloat,
        headerSurfaceHeight: CGFloat? = nil,
        headerHitHeights: [CGFloat] = [],
        bodyHeight: CGFloat,
        footerHeight: CGFloat,
        contentToken: Int = 0,
        @ViewBuilder headerBand: () -> Header,
        @ViewBuilder bodyBand: () -> Body,
        @ViewBuilder footerBand: () -> Footer
    ) -> CircularWeekPageBands {
        CircularWeekPageBands(
            logicalIndex: logicalIndex,
            header: AnyView(headerBand()),
            body: AnyView(bodyBand()),
            footer: AnyView(footerBand()),
            headerHeight: headerHeight,
            headerSurfaceHeight: headerSurfaceHeight,
            headerHitHeights: headerHitHeights,
            bodyHeight: bodyHeight,
            footerHeight: footerHeight,
            contentToken: contentToken
        )
    }
}
