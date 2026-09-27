import Foundation

#if os(macOS)
import AppKit

enum MatrixGridPinnedHeaderOffset {
    static func offset(
        contentOriginMarker: NSView,
        in scrollView: NSScrollView
    ) -> CGSize {
        let markerTopLeading = NSPoint(
            x: contentOriginMarker.bounds.minX,
            y: contentOriginMarker.isFlipped
                ? contentOriginMarker.bounds.minY
                : contentOriginMarker.bounds.maxY
        )
        let origin = contentOriginMarker.convert(
            markerTopLeading,
            to: scrollView.contentView
        )
        let visibleOrigin = scrollView.contentView.bounds.origin
        return CGSize(
            width: origin.x - visibleOrigin.x,
            height: origin.y - visibleOrigin.y
        )
    }
}
#endif
