import SwiftUI
@testable import DayTimeline

/// Link against the Debug app module; no app launch or production stores required.
@main
enum AppearanceLabRenderingTests {
    @MainActor static func main() {
        #if os(macOS)
        assertCalendarUnderlayGeometry()
        assertCalendarChromeBlending()
        assertCalendarHeaderSpacing()
        #endif
        let settings = WatercolorSettings(intensity: 0)
        for scheme in [ColorScheme.light, .dark] {
            let field = WatercolorField(background: .system, settings: settings, colorScheme: scheme)
            #if os(macOS)
            assert(field.baseColor == Color(nsColor: .windowBackgroundColor))
            #else
            assert(field.baseColor == Color(uiColor: .systemBackground))
            #endif
            assert(field.settings.effectiveOpacity == 0)
        }
        for background in AppBackgroundChoice.allCases where background != .system {
            let field = WatercolorField(background: background, settings: settings, colorScheme: .light)
            assert(field.baseColor == background.rgb!.color, "Original fill must preserve the exact base")
            let printField = VintagePrintField(background: background, settings: VintagePrintSettings(intensity: 0), colorScheme: .light)
            assert(printField.baseColor == background.rgb!.color, "Print must preserve the imported base hue")
        }
        assert(VintagePrintTexture.masks.inkLight != nil && VintagePrintTexture.masks.grainDark != nil,
               "The native app must bundle and decode the print material")
        assertBroadSoftInk()
        assertPrintTileContinuity()
        for background in [AppBackgroundChoice.navyBlue, .beige] {
            let original = renderedColors(VintagePrintField(background: background, settings: VintagePrintSettings(intensity: 0), colorScheme: .light))
            let printColors = renderedColors(VintagePrintField(background: background, settings: VintagePrintSettings(), colorScheme: .light))
            assert(printColors.count > original.count + 20, "Print must add visible ink variation on both dark and light bases")
        }
        let palette = AppearanceLabPalette(categoryTheme: "gradientFamilies", background: "system",
                                           temporalBackground: "midnightGreenBeige", sessionStyle: "clean",
                                           categories: [], capturedAt: .now)
        assert(palette.surfaces == [.midnightGreen, .beige])
        var navyPalette = palette
        navyPalette.temporalBackground = "navyBlueBeige"
        assert(navyPalette.surfaces == [.navyBlue, .beige], "Lab must preserve the new past/future combination")
        let seaPalette = palette.followingBackground(background: AppBackgroundChoice.seaBlue.rawValue, temporalBackground: "off")
        assert(seaPalette.surfaces == [.seaBlue], "A solid background change must replace the old Lab surfaces")
        let seaCombination = palette.followingBackground(background: "system", temporalBackground: "seaBlueBeige")
        assert(seaCombination.surfaces == [.seaBlue, .beige], "Both style tabs must receive the current temporal surfaces")
        let originalSea = WatercolorField(background: seaPalette.surfaces[0], settings: WatercolorSettings(intensity: 0), colorScheme: .light)
        let printedSea = VintagePrintField(background: seaPalette.surfaces[0], settings: VintagePrintSettings(intensity: 0), colorScheme: .light)
        assert(originalSea.baseColor == AppBackgroundChoice.seaBlue.rgb!.color)
        assert(printedSea.baseColor == originalSea.baseColor)
        print("Appearance Lab native/custom base-color tests passed")
    }

    #if os(macOS)
    @MainActor private static func assertCalendarHeaderSpacing() {
        let renderer = ImageRenderer(content: Color.white.frame(width: 20, height: 20)
            .calendarHeaderVerticalPadding(10))
        renderer.scale = 1
        let image = renderer.cgImage!
        assert(image.height == 32, "A 20pt header must have 2pt above and the original 10pt below")
        for (row, alpha) in [(1, 0), (2, 255), (21, 255), (22, 0)] {
            let sample = image.cropping(to: CGRect(x: 10, y: row, width: 1, height: 1))!
            var pixel = [UInt8](repeating: 0, count: 4)
            pixel.withUnsafeMutableBytes { buffer in
                let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                    bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            assert(Int(pixel[3]) == alpha, "Only the top gap should shrink, not the bottom gap")
        }
        let weekRenderer = ImageRenderer(content: Color.white.frame(width: 20, height: 20)
            .calendarHeaderVerticalPadding(10, macBottomPadding: 6))
        weekRenderer.scale = 1
        assert(weekRenderer.cgImage!.height == 28,
               "The month row must have 2pt above and 6pt before the weekday row")
    }

    /// A beige day must show through the blue tint without fading the controls.
    @MainActor private static func assertCalendarChromeBlending() {
        let suite = "CalendarChromeBlendingTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("system", forKey: CustomAppearancePreferences.backgroundChoiceKey)
        defaults.set("seaBlueBeige", forKey: CustomAppearancePreferences.temporalBackgroundChoiceKey)
        for (underlay, expected) in [
            (Color(red: 62 / 255.0, green: 100 / 255.0, blue: 145 / 255.0), [62, 100, 145]),
            (Color(red: 247 / 255.0, green: 244 / 255.0, blue: 213 / 255.0), [75, 110, 150])
        ] {
            let content = Color.clear.frame(width: 20, height: 20)
                .overlay { Color.white.frame(width: 4, height: 4) }
                .calendarHeaderSurface().background(underlay)
                .defaultAppStorage(defaults).environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 1
            let image = renderer.cgImage!
            var pixels = [UInt8](repeating: 0, count: 20 * 20 * 4)
            pixels.withUnsafeMutableBytes { buffer in
                let context = CGContext(data: buffer.baseAddress, width: 20, height: 20,
                    bitsPerComponent: 8, bytesPerRow: 20 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(image, in: CGRect(x: 0, y: 0, width: 20, height: 20))
            }
            for channel in 0..<3 {
                assert(abs(Int(pixels[channel]) - expected[channel]) <= 2,
                       "Blue chrome must blend with the day underneath at 6.8% transparency: \(pixels.prefix(4))")
                assert(pixels[(10 * 20 + 10) * 4 + channel] == 255,
                       "The tint must not lower the opacity of its controls")
            }
        }
        // A real top safe area catches the date header's background extending
        // into the titlebar. A second tint there would turn 93.2% opacity into 99.5%.
        let chrome = CalendarChromeOverlay {
            Color.clear.frame(height: 20).calendarHeaderSurface()
        } canvas: { _ in
            Color(red: 247 / 255.0, green: 244 / 255.0, blue: 213 / 255.0)
        }
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 20) }
        .defaultAppStorage(defaults).environment(\.colorScheme, .dark)
        let chromeColors = renderedColors(chrome)
        assert(chromeColors.allSatisfy { pixel in
            let red = Int((pixel >> 16) & 255), green = Int((pixel >> 8) & 255), blue = Int(pixel & 255)
            return (abs(red - 75) <= 2 && abs(green - 110) <= 2 && abs(blue - 150) <= 2)
                || (abs(red - 247) <= 1 && abs(green - 244) <= 1 && abs(blue - 213) <= 1)
        }, "Titlebar and date header must use one tint, not overlapping blue layers: \(chromeColors.sorted())")
    }

    @MainActor private static func assertCalendarUnderlayGeometry() {
        let view = CircularWeekTimelineContainerView(frame: CGRect(x: 0, y: 0, width: 700, height: 600))
        view.topOverlayInset = 90
        view.setPages([CircularWeekPageBands(logicalIndex: 0, header: AnyView(Color.blue),
            body: AnyView(Color.yellow), footer: AnyView(Color.clear), headerHeight: 38,
            bodyHeight: 1344, footerHeight: 42)], contentVersion: 0)
        view.apply(CircularWeekVerticalRequest(offset: 448, animated: false))
        view.layoutSubtreeIfNeeded()
        let scroll = view.subviews.compactMap { $0 as? NSScrollView }.first!
        let bodyHost = scroll.documentView!.subviews.compactMap { $0 as? NSHostingView<AnyView> }.first!
        assert(bodyHost.safeAreaRegions.isEmpty, "Fixed-size bands must not inset the grid a second time for the native titlebar")
        assert(scroll.frame.minY == 0 && scroll.frame.height == 600, "The grid viewport must fill the whole calendar")
        assert(scroll.contentView.frame.minY == 0, "Insets must not clip the canvas below the translucent headers")
        assert(abs(scroll.contentView.bounds.minY - 320) < 0.5, "Jump requests must retain their visible time below the headers")
        view.apply(CircularWeekVerticalRequest(offset: 0, animated: false))
        view.layoutSubtreeIfNeeded()
        assert(abs(scroll.contentView.bounds.minY + 128) < 0.5, "The first hour must remain reachable")
    }
    #endif

    /// Catch shrinking the uneven-ink field back into fast-changing little spots,
    /// including accidentally applying the enlarged scale to the fine-grain layer.
    @MainActor private static func assertBroadSoftInk() {
        for background in [AppBackgroundChoice.seaBlue, .navyBlue, .beige] {
            let ink = renderedRedChannel(VintagePrintField(background: background,
                settings: VintagePrintSettings(intensity: 1, inkContrast: 1, grain: 0), colorScheme: .light))
            let near = meanSquaredDifference(ink, distance: 16)
            let far = meanSquaredDifference(ink, distance: 96)
            print("Uneven ink \(background.rawValue): near/far = \(near / far), broad variation = \(far)")
            assert(far > 1, "Larger, softer ink must still show visible light/dark variation")
            assert(near / far < 0.07,
                   "Uneven ink must change gradually across broad regions, not small spots")
        }
        let grain = renderedRedChannel(VintagePrintField(background: .seaBlue,
            settings: VintagePrintSettings(intensity: 1, inkContrast: 0, grain: 1), colorScheme: .light))
        assert(meanSquaredDifference(grain, distance: 2) / meanSquaredDifference(grain, distance: 32) > 0.4,
               "Fine grain must retain its small-scale detail instead of enlarging with the ink")
    }

    @MainActor private static func renderedRedChannel(_ view: some View) -> [Double] {
        let renderer = ImageRenderer(content: view.frame(width: 768, height: 512)
            .environment(\.displayScale, 1))
        renderer.scale = 1
        let image = renderer.cgImage!
        var pixels = [UInt8](repeating: 0, count: 768 * 512 * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 768, height: 512, bitsPerComponent: 8,
                bytesPerRow: 768 * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: 768, height: 512))
        }
        return stride(from: 0, to: pixels.count, by: 4).map { Double(pixels[$0]) }
    }

    private static func meanSquaredDifference(_ pixels: [Double], distance: Int) -> Double {
        var total = 0.0
        for y in 0..<(512 - distance) {
            for x in 0..<(768 - distance) {
                let origin = pixels[y * 768 + x]
                let horizontal = pixels[y * 768 + x + distance] - origin
                let vertical = pixels[(y + distance) * 768 + x] - origin
                total += horizontal * horizontal + vertical * vertical
            }
        }
        return total / Double(2 * (512 - distance) * (768 - distance))
    }

    @MainActor private static func assertPrintTileContinuity() {
        // Also cover a fractional tile width and Retina rendering, not just the default scale.
        for (printScale, renderScale, placement) in [(1.0, 1.0, 0.0), (0.75, 1.0, 0.0), (1.3, 2.0, 0.0), (1.3, 2.0, 0.125)] {
            assertPrintTileContinuity(printScale: printScale, renderScale: renderScale, placement: placement, inkOnly: false)
            assertPrintTileContinuity(printScale: printScale, renderScale: renderScale, placement: placement, inkOnly: true)
        }
    }

    @MainActor private static func assertPrintTileContinuity(printScale: Double, renderScale: Double, placement: Double, inkOnly: Bool) {
        // Cross at least two joins, including a fractional placement like a calendar/card origin.
        // At fractional scales the independently snapped layers can join on different pixels.
        // Check ink without grain so adjacent natural grain detail isn't mistaken for an ink seam.
        let tilePointSide = inkOnly ? 1536.0 : 384.0
        let pointSide = max(900, ceil(tilePointSide * printScale * 2 + 100))
        // Long narrow strips cover both axes without allocating an enormous Retina square.
        for vertical in [true, false] {
            let width = vertical ? pointSide : 128
            let height = vertical ? 128 : pointSide
            let renderer = ImageRenderer(content: VintagePrintField(background: .seaBlue,
                settings: VintagePrintSettings(grain: inkOnly ? 0 : 0.65, scale: printScale), colorScheme: .light)
                .frame(width: width, height: height).environment(\.displayScale, renderScale)
                .offset(x: placement, y: placement)
                .frame(width: width + 2, height: height + 2, alignment: .topLeading)
                .background(AppBackgroundChoice.seaBlue.rgb!.color))
            renderer.scale = renderScale
            let image = renderer.cgImage!
            let pixelWidth = image.width, pixelHeight = image.height
            var pixels = [UInt8](repeating: 0, count: pixelWidth * pixelHeight * 4)
            pixels.withUnsafeMutableBytes { buffer in
                let context = CGContext(data: buffer.baseAddress, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
                    bytesPerRow: pixelWidth * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(image, in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
            }
            let tilePixels = (tilePointSide * printScale * renderScale).rounded()
            let sampleCount = vertical ? pixelHeight : pixelWidth
            for join in (1...2).map({ Int((tilePixels * Double($0) + placement * renderScale).rounded()) }) {
                for channel in 0..<3 {
                    var step = 0.0
                    for coordinate in 0..<sampleCount {
                        let index = vertical ? coordinate * pixelWidth + join : join * pixelWidth + coordinate
                        let previous = index - (vertical ? 1 : pixelWidth)
                        step += Double(pixels[index * 4 + channel]) - Double(pixels[previous * 4 + channel])
                    }
                    assert(abs(step / Double(sampleCount)) < 0.5,
                           "Tile step \(step / Double(sampleCount)), vertical \(vertical), ink-only \(inkOnly), print scale \(printScale), render scale \(renderScale), join \(join)")
                }
            }
        }
    }

    @MainActor private static func renderedColors(_ view: some View) -> Set<UInt32> {
        let renderer = ImageRenderer(content: view.frame(width: 160, height: 120))
        let image = renderer.cgImage!
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var colors = Set<UInt32>()
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let red = UInt32(pixels[offset]) << 16
            let green = UInt32(pixels[offset + 1]) << 8
            colors.insert(red | green | UInt32(pixels[offset + 2]))
        }
        return colors
    }
}
