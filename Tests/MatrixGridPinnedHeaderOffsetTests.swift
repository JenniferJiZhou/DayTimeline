import AppKit

final class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

private func assertOffset(
    _ actual: CGSize,
    equals expected: CGSize,
    file: StaticString = #file,
    line: UInt = #line
) {
    precondition(
        abs(actual.width - expected.width) < 0.001
            && abs(actual.height - expected.height) < 0.001,
        "Expected pinned-header offset \(expected), got \(actual)",
        file: file,
        line: line
    )
}

@main
enum MatrixGridPinnedHeaderOffsetTests {
    static func main() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        let documentView = FlippedDocumentView(
            frame: NSRect(x: 0, y: 0, width: 1_200, height: 900)
        )
        let contentOriginMarker = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        documentView.addSubview(contentOriginMarker)
        scrollView.documentView = documentView

        assertOffset(
            MatrixGridPinnedHeaderOffset.offset(
                contentOriginMarker: contentOriginMarker,
                in: scrollView
            ),
            equals: .zero
        )

        // Regression: the observer may attach after SwiftUI has already restored a
        // non-zero scroll position. The header offset must still be absolute rather
        // than treating that attachment position as a new zero point.
        scrollView.contentView.scroll(to: NSPoint(x: 168, y: 64))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        assertOffset(
            MatrixGridPinnedHeaderOffset.offset(
                contentOriginMarker: contentOriginMarker,
                in: scrollView
            ),
            equals: CGSize(width: -168, height: -64)
        )

        scrollView.contentView.scroll(to: NSPoint(x: 336, y: 128))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        assertOffset(
            MatrixGridPinnedHeaderOffset.offset(
                contentOriginMarker: contentOriginMarker,
                in: scrollView
            ),
            equals: CGSize(width: -336, height: -128)
        )

        print("Matrix grid pinned-header offset tests passed")
    }
}
