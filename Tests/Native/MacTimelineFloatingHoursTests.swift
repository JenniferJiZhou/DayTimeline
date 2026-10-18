import AppKit
import QuartzCore
import SwiftUI
@testable import DayTimeline

/// Exercises the real native clipping/compositing boundary, not source text.
/// A session crossing the old right-hand gutter must remain inside the body
/// viewport, above the background but below the click-through hour numbers.
@MainActor @main enum MacTimelineFloatingHoursTests {
    static func main() {
        _ = NSApplication.shared
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let day = calendar.startOfDay(for: .now)
        let container = CircularWeekTimelineContainerView(frame: CGRect(x: 0, y: 0, width: 700, height: 700))
        let pages = [-1, 0, 1].map { index in
            CircularWeekPageBands(logicalIndex: index, header: AnyView(Color.clear),
                body: AnyView(Color.red), footer: AnyView(Color.clear),
                headerHeight: 80, headerSurfaceHeight: 38, bodyHeight: 1344, footerHeight: 42)
        }
        container.setPages(pages, contentVersion: 1)
        container.hourLabelConfiguration = MacWeekHourLabelConfiguration(weekZeroStart: day,
            calendar: calendar, background: .system, temporalBackground: .seaBlueBeige)
        container.layout()
        let scroll = container.subviews.compactMap { $0 as? NSScrollView }.only
        let digits = container.subviews.compactMap { $0 as? MacTimelineHourLabelsView }.only
        let background = container.subviews.first { $0.identifier?.rawValue == "timelineHourMargin" }!
        let header = container.subviews.first {
            $0.frame.height == 80 && $0.subviews.compactMap { $0 as? NSHostingView<AnyView> }.count == 3
        }!
        precondition(header.layer?.mask == nil || header.layer!.mask!.frame.maxX == 700,
            "The weekday header must reach the outer edge without exposing a bright two-point seam")
        precondition(scroll.frame.maxX == 700 && scroll.documentView!.frame.width == 700,
            "Sessions must remain visible across the entire calendar, including behind the hour numbers")
        precondition(scroll.layer?.mask == nil || scroll.layer!.mask!.frame.maxX >= 700,
            "The body mask must not cut a session off at the old hour-gutter boundary")
        let backgroundIndex = container.subviews.firstIndex(of: background)!
        let sessionIndex = container.subviews.firstIndex(of: scroll)!
        let digitIndex = container.subviews.firstIndex(of: digits)!
        precondition(backgroundIndex < sessionIndex && sessionIndex < digitIndex,
            "Only the digits belong above sessions; their background must be underneath")
        precondition(digits.frame == CGRect(x: 678, y: 38, width: 22, height: 662),
            "Only the 38-point opaque header surface is excluded; the footer remains an overlay")
        precondition(digits.hitTest(CGPoint(x: 688, y: 350)) == nil)
        let hosts = scroll.documentView!.subviews.compactMap { $0 as? NSHostingView<AnyView> }
        let sessionProbes = hosts.map { host in
            let button = NSButton(frame: host.bounds)
            button.title = "Interactive session probe"
            button.autoresizingMask = [.width, .height]
            host.addSubview(button)
            return button
        }
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
        let guideViews = hosts.flatMap { host in
            (0..<7).map { column in
                let view = MacWeekHourGuideLinesView(frame: CGRect(x: CGFloat(column * 100), y: 0, width: 100, height: 1345.25))
                view.configure(day: day, calendar: calendar, currentTime: noon, hourHeight: 56,
                    background: .system, temporalBackground: .seaBlueBeige)
                host.addSubview(view)
                precondition(view.hitTest(.zero) == nil)
                let layers = view.layer!.sublayers!
                precondition(layers.count == 25 && layers[3].frame.minY == 168)
                precondition(layers[0].opacity == 0.3 && layers[3].opacity == 0.12)
                assertColor(layers[3].backgroundColor!, equals: AppBackgroundChoice.beige.rgb!.color)
                assertColor(layers[20].backgroundColor!, equals: AppBackgroundChoice.seaBlue.rgb!.color)
                return view
            }
        }
        let initialDigitFrame = digits.frame
        for position: CGFloat in [0.99, -1, -0.99, -0.97, -0.25, -0.02, 0, 0.02, 0.25, 0.97, 1] {
            container.setExternalPosition(position)
            container.layout()
            precondition(hosts.contains { $0.frame.contains(CGPoint(x: 688, y: 200)) },
                "A neighbouring week's session must continue underneath the stationary numbers in either direction")
            precondition(hosts.allSatisfy { $0.frame.width == 700 },
                "Header, body, footer and page stride must share the whole calendar width, without a hidden extra day strip")
            precondition(digits.frame == initialDigitFrame)
            assertGuideEndpoint(guideViews, in: container, equals: 678)
            let hit = container.hitTest(CGPoint(x: 688, y: 350))
            precondition(sessionProbes.contains { hit === $0 || hit?.isDescendant(of: $0) == true },
                "The interactive session itself must receive the hit, not an empty document view or opaque rail")
        }
        container.apply(CircularWeekVerticalRequest(offset: 448, animated: false))
        container.layout()
        let numberLayer = digits.layer!.sublayers!.only
        precondition(abs(numberLayer.position.y + scroll.contentView.bounds.minY) < 0.001)
        container.topOverlayInset = 92
        container.setFrameSize(CGSize(width: 420, height: 700))
        container.layout()
        precondition(scroll.frame.maxX == 420 && scroll.documentView!.frame.width == 420)
        precondition(digits.frame.minX == 398 && digits.frame.width == 22 && digits.frame.minY == 130)
        precondition(hosts.allSatisfy { $0.frame.width == 420 })
        assertGuideEndpoint(guideViews, in: container, equals: 398)
        container.hourLabelConfiguration = nil
        container.layout()
        precondition(digits.isHidden && background.isHidden && scroll.frame.width == 420)
        precondition(guideViews.allSatisfy { $0.layer!.mask!.frame.width == $0.bounds.width },
            "Without hour numbers, the guide-only clip must disappear too")
        verifyRepresentableMounting(day: day, noon: noon, calendar: calendar)
        print("PASS: floating hour digits, full-width session visibility and hit testing, both swipe directions and week boundaries, aligned bands, resize and vertical tracking")
    }

    private static func verifyRepresentableMounting(day: Date, noon: Date, calendar: Calendar) {
        let container = CircularWeekTimelineContainerView(frame: CGRect(x: 0, y: 0, width: 700, height: 700))
        let pages = [-1, 0, 1].map { index in
            CircularWeekPageBands(logicalIndex: index, header: AnyView(Color.clear),
                body: AnyView(HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { _ in
                        MacWeekHourGuideLines(day: day, calendar: calendar, currentTime: noon,
                            hourHeight: 56, background: .system, temporalBackground: .seaBlueBeige)
                            .frame(width: 100, height: 1345.25)
                    }
                }), footer: AnyView(Color.clear), headerHeight: 80,
                headerSurfaceHeight: 38, bodyHeight: 1344, footerHeight: 42)
        }
        container.hourLabelConfiguration = MacWeekHourLabelConfiguration(weekZeroStart: day,
            calendar: calendar, background: .system, temporalBackground: .seaBlueBeige)
        container.setPages(pages, contentVersion: 1)
        let window = NSWindow(contentRect: container.frame, styleMask: .borderless,
            backing: .buffered, defer: false)
        window.contentView = container // Offscreen test window; never ordered onscreen.
        container.layoutSubtreeIfNeeded()
        let guides = descendantGuides(in: container)
        precondition(guides.count == 21, "The actual SwiftUI wrapper must mount seven guide views per buffered week")
        for position: CGFloat in [-0.99, 0, 0.5, 0.99] {
            container.setExternalPosition(position)
            container.layoutSubtreeIfNeeded()
            assertGuideEndpoint(guides, in: container, equals: 678)
        }
        container.setPages(pages, contentVersion: 2)
        container.layoutSubtreeIfNeeded()
        let reloaded = descendantGuides(in: container)
        precondition(reloaded.count == 21)
        assertGuideEndpoint(reloaded, in: container, equals: 678)
        window.contentView = nil
    }

    private static func descendantGuides(in view: NSView) -> [MacWeekHourGuideLinesView] {
        view.subviews.flatMap { child in
            (child as? MacWeekHourGuideLinesView).map { [$0] } ?? descendantGuides(in: child)
        }
    }

    private static func assertGuideEndpoint(_ views: [MacWeekHourGuideLinesView],
                                           in container: NSView, equals expected: CGFloat) {
        let visibleEnds = views.compactMap { view -> CGFloat? in
            let frame = view.convert(view.bounds, to: container)
            let width = view.layer!.mask!.frame.width
            guard width > 0, frame.maxX > 0 else { return nil }
            return frame.minX + width
        }
        precondition(abs(visibleEnds.max()! - expected) < 0.001,
            "Horizontal guides must keep their original endpoint throughout swipes and resize")
    }

    private static func assertColor(_ actual: CGColor, equals expected: Color) {
        let actual = NSColor(cgColor: actual)!.usingColorSpace(.sRGB)!
        let expected = NSColor(expected).usingColorSpace(.sRGB)!
        precondition(abs(actual.redComponent - expected.redComponent) < 0.001
            && abs(actual.greenComponent - expected.greenComponent) < 0.001
            && abs(actual.blueComponent - expected.blueComponent) < 0.001,
            "Separating the guides must preserve their existing past/future counterpart colors")
    }
}

private extension Array {
    var only: Element { precondition(count == 1); return self[0] }
}
