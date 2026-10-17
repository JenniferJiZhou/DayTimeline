import AppKit
import QuartzCore
import SwiftUI
@testable import DayTimeline

/// Compile against the built Debug app module and dylib. No app launch or
/// production calendar store is needed; the aggregate standalone runner does
/// not link app-module tests.
@main enum MacTimelineHourLabelsTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let day = calendar.startOfDay(for: .now)
        let labels = MacTimelineHourLabelsView(frame: CGRect(x: 0, y: 0, width: 1000, height: 1728))
        labels.configure(day: day, calendar: calendar, hourHeight: 72,
                         background: .system, temporalBackground: .midnightGreenBeige)
        let group = labels.layer!.sublayers!.only
        let hours = group.sublayers!.map { $0 as! CATextLayer }
        precondition(hours.count == 24)
        let digits = hours[16].string as? NSAttributedString
        precondition(digits?.string == "16", "Hour digits must retain their text when given a heavier stroke")
        precondition((digits?.attribute(.strokeWidth, at: 0, effectiveRange: nil) as? NSNumber)?.doubleValue ?? 0 < 0,
                     "Hour digits should have a subtle filled outline, not change font or size")
        precondition(hours[16].frame == CGRect(x: 980, y: 1150, width: 20, height: 18))
        precondition(hours.allSatisfy { ($0.string as! NSAttributedString).size().width < $0.frame.width },
                     "All one- and two-digit hours must fit the narrower margin without truncating")
        precondition(hours.allSatisfy { $0.alignmentMode == .left },
                     "One- and two-digit hours should start close to the line end, not the outer edge")
        precondition(hours.allSatisfy { $0.opacity == 0.68 },
                     "Sharing the Nowline color must preserve the subdued hour-number opacity")
        precondition(labels.layer!.backgroundColor == nil && group.backgroundColor == nil)
        precondition(hours.allSatisfy { $0.backgroundColor == nil })
        precondition(labels.trackingAreas.isEmpty)
        precondition(labels.hitTest(CGPoint(x: 984, y: 1160)) == nil)
        for hour in hours { assertColor(hour, equals: ContinuousNowIndicator.orange) }

        labels.configure(day: calendar.date(byAdding: .day, value: -7, to: day)!,
                         calendar: calendar, hourHeight: 72,
                         background: .beige, temporalBackground: .off)
        for hour in hours { assertColor(hour, equals: ContinuousNowIndicator.orange) }

        labels.setFrameSize(CGSize(width: 700, height: 400))
        labels.configure(day: day, calendar: calendar, hourHeight: 56,
                         background: .system, temporalBackground: .midnightGreenBeige)
        labels.setVerticalOffset(448)
        precondition(group.position == CGPoint(x: 0, y: -448))
        precondition(hours[16].frame == CGRect(x: 680, y: 894, width: 20, height: 18))
        precondition(hours[16].frame.minY + group.position.y == 446)

        let narrowScroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 240, height: 400))
        narrowScroll.hasVerticalScroller = false
        narrowScroll.hasHorizontalScroller = false
        narrowScroll.documentView = labels
        labels.layout()
        precondition(hours[16].frame.minX == 680,
                     "A narrow Compare viewport must not move hour numbers back over the event grid")
        narrowScroll.contentView.scroll(to: CGPoint(x: 100, y: 0))
        precondition(hours[16].frame.minX == 680)
        narrowScroll.contentView.scroll(to: CGPoint(x: 460, y: 0))
        precondition(hours[16].frame.minX - narrowScroll.contentView.bounds.minX == 220,
                     "At the calendar's right edge, digits must appear in its margin beyond the grid")
        precondition(hours[16].frame.minX >= 678)

        let container = CircularWeekTimelineContainerView(frame: CGRect(x: 0, y: 0, width: 700, height: 700))
        let pages = [-1, 0, 1].map { index in
            CircularWeekPageBands(logicalIndex: index, header: AnyView(EmptyView()), body: AnyView(EmptyView()),
                footer: AnyView(EmptyView()), headerHeight: 80, headerSurfaceHeight: 38,
                bodyHeight: 1344, footerHeight: 42)
        }
        container.setPages(pages, contentVersion: 1)
        container.hourLabelConfiguration = MacWeekHourLabelConfiguration(weekZeroStart: day, calendar: calendar,
            background: .system, temporalBackground: .midnightGreenBeige)
        container.layout()
        let overlay = container.subviews.compactMap { $0 as? MacTimelineHourLabelsView }.only
        let scroll = container.subviews.compactMap { $0 as? NSScrollView }.only
        precondition(scroll.frame.width == 678, "Week must leave only 22 points outside the seven-day grid")
        precondition(scroll.layer?.mask?.frame.width == 676,
                     "The viewport must omit its outer vertical separator, without removing internal day lines")
        precondition(overlay.frame.minX == scroll.frame.maxX && overlay.frame.width == 22,
                     "Hour numbers must sit outside the grid, not over the final day")
        let pageHosts = scroll.documentView!.subviews.compactMap { $0 as? NSHostingView<AnyView> }
        precondition(pageHosts.map { $0.frame.width }.allSatisfy { $0 == 678 })
        precondition(pageHosts.map { $0.frame.minX }.sorted() == [-678, 0, 678])
        let margin = container.subviews.first { $0.identifier?.rawValue == "timelineHourMargin" }
        precondition(margin != nil, "The Week margin must continue the adjacent day's background")
        let marginHost = margin!.subviews.compactMap { $0 as? NSHostingView<AnyView> }.only
        assertRenderedBackground(marginHost.rootView, equals: AppBackgroundChoice.beige.rgb!)
        overlay.layout()
        let pinnedGroup = overlay.layer!.sublayers!.only
        let pinnedHours = pinnedGroup.sublayers!.map { $0 as! CATextLayer }
        let frameBefore = overlay.frame
        let hourFrameBefore = pinnedHours[16].frame
        for hour in pinnedHours { assertColor(hour, equals: ContinuousNowIndicator.orange) }
        container.setExternalPosition(0.5)
        container.layout()
        precondition(pageHosts.map { $0.frame.minX }.sorted() == [-1017, -339, 339],
                     "Paging must use the reduced grid width so adjacent weeks do not leave gaps")
        precondition(overlay.frame == frameBefore && pinnedHours[16].frame == hourFrameBefore,
                     "A partial week must not translate the right-hand numbers horizontally")
        container.setExternalPosition(-1)
        container.layout()
        assertRenderedBackground(marginHost.rootView, equals: AppBackgroundChoice.midnightGreen.rgb!)
        for hour in pinnedHours { assertColor(hour, equals: ContinuousNowIndicator.orange) }
        container.apply(CircularWeekVerticalRequest(offset: 448, animated: false))
        container.layout()
        precondition(abs(scroll.contentView.bounds.minY - 448) < 0.001,
                     "The test must actually scroll, not compare two unchanged zero offsets")
        precondition(abs(pinnedGroup.position.y + scroll.contentView.bounds.minY) < 0.001,
                     "Vertical movement must stay on the same hour lines")
        precondition(margin!.frame.minX == 676 && margin!.frame.maxX == overlay.frame.maxX
            && margin!.frame.minY == overlay.frame.minY && margin!.frame.maxY == overlay.frame.maxY
            && marginHost.frame.width == 24 && marginHost.frame.minY == pinnedGroup.position.y,
                     "The background split must follow the same vertical offset as the grid and digits")
        precondition(overlay.frame == frameBefore)
        precondition(overlay.hitTest(CGPoint(x: 688, y: 100)) == nil)
        container.topOverlayInset = 92
        container.layout()
        container.apply(CircularWeekVerticalRequest(offset: 448, animated: false))
        container.layout()
        precondition(abs(scroll.contentView.bounds.minY - 318) < 0.001)
        precondition(overlay.frame.minY == 130,
                     "The hour numbers must not paint behind navigation buttons or weekday titles")
        precondition(abs(overlay.frame.minY + pinnedGroup.position.y - (-318)) < 0.001,
                     "A transparent calendar-header inset must not desynchronize the hour numbers")
        container.setFrameSize(CGSize(width: 420, height: 700))
        container.layout()
        overlay.layout()
        precondition(scroll.frame.width == 398 && overlay.frame.minX == 398 && overlay.frame.width == 22)
        precondition(scroll.layer?.mask?.frame.width == 396)
        precondition(pageHosts.allSatisfy { $0.frame.width == 398 })
        precondition(overlay.frame.minX + pinnedHours[16].frame.minX >= scroll.frame.maxX,
                     "After resizing, no hour glyph may return to the event grid")
        container.hourLabelConfiguration = nil
        container.layout()
        precondition(scroll.frame.width == 420 && overlay.isHidden,
                     "No gutter should remain when hour labels are disabled")
        precondition(scroll.layer?.mask?.frame.width == 420)
        precondition(margin!.isHidden)
        print("PASS: native no-background numbers, right-edge placement, vertical tracking, partial-week pinning, shared Nowline color across backgrounds, and click-through")
    }

    @MainActor private static func assertRenderedBackground(_ view: AnyView, equals expected: DayTimeline.RGBColor) {
        let renderer = ImageRenderer(content: view.frame(width: 30, height: 1344))
        renderer.scale = 1
        let image = renderer.cgImage!
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        precondition(abs(Double(pixel[0]) / 255 - expected.red) < 0.01
            && abs(Double(pixel[1]) / 255 - expected.green) < 0.01
            && abs(Double(pixel[2]) / 255 - expected.blue) < 0.01 && pixel[3] == 255,
            "The rendered margin must match the adjacent calendar color, not the outer app color")
    }

    @MainActor private static func assertColor(_ label: CATextLayer, equals expected: Color) {
        let color = NSColor(cgColor: label.foregroundColor!)!.usingColorSpace(.sRGB)!
        let nowline = NSColor(expected).usingColorSpace(.sRGB)!
        precondition(abs(color.redComponent - nowline.redComponent) < 0.001,
                     "Hour numbers must share the Nowline color, not the background counterpart")
        precondition(abs(color.greenComponent - nowline.greenComponent) < 0.001)
        precondition(abs(color.blueComponent - nowline.blueComponent) < 0.001)
        precondition(abs(color.alphaComponent - nowline.alphaComponent) < 0.001)
        if let text = label.string as? NSAttributedString {
            for key in [NSAttributedString.Key.foregroundColor, .strokeColor] {
                let ink = (text.attribute(key, at: 0, effectiveRange: nil) as? NSColor)?.usingColorSpace(.sRGB)
                precondition(ink != nil && abs(ink!.redComponent - nowline.redComponent) < 0.001
                    && abs(ink!.greenComponent - nowline.greenComponent) < 0.001
                    && abs(ink!.blueComponent - nowline.blueComponent) < 0.001,
                    "Filled and stroked attributed digits must both use the shared Nowline ink")
            }
            let font = text.attribute(.font, at: 0, effectiveRange: nil) as! NSFont
            precondition(font.fontName == AppTypography.fontName(for: .number) && font.pointSize == label.fontSize)
        }
    }
}

private extension Array {
    var only: Element {
        precondition(count == 1)
        return self[0]
    }
}
