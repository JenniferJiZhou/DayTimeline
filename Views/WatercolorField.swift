import SwiftUI
import ImageIO

/// A static painted field. Keep its full canvas size stable and mask the result,
/// rather than resizing pigment geometry whenever the past/future boundary moves.
struct WatercolorField: View {
    var baseColor: Color
    var bloomColors: [Color]
    var settings: WatercolorSettings
    var pigmentLight: Color = .white
    var pigmentDark: Color = .black
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            baseColor
            if !reduceTransparency && settings.effectiveOpacity > 0 && !bloomColors.isEmpty {
                // Tint density masks with nearby pigments rather than white/black.
                // This also preserves visible warm variation on a nearly white base.
                pigmentLayer(PaintedPigmentMap.masks.light, color: pigmentLight)
                pigmentLayer(PaintedPigmentMap.masks.dark, color: pigmentDark)
                Canvas { context, size in
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: min(max(settings.blurRadius, 0), 140)))
                        for (index, bloom) in Self.blooms.enumerated() {
                            let scale = min(max(settings.bloomScale, 0.5), 2.5)
                            let width = max(size.width, 160) * bloom.width * scale
                            let height = min(size.height, 900) * bloom.height * scale
                            let rect = CGRect(
                                x: size.width * bloom.x - width / 2,
                                y: size.height * bloom.y - height / 2,
                                width: width, height: height
                            )
                            layer.fill(
                                Self.pigmentPath(in: rect),
                                with: .color(bloomColors[index % bloomColors.count]
                                    .opacity(settings.effectiveOpacity * 0.28))
                            )
                        }
                    }
                }
            }
        }
        .compositingGroup()
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func pigmentLayer(_ mask: CGImage?, color: Color) -> some View {
        if let mask {
            color.opacity(min(settings.effectiveOpacity * 6.25, 0.80))
                .mask {
                    Image(decorative: mask, scale: 1.5 / min(max(settings.bloomScale, 0.5), 2.5))
                        .resizable(resizingMode: .tile)
                        .interpolation(.medium)
                }
        }
    }

    // Alternating light/dark positions avoid systematic left/right or top/bottom shading.
    private static let blooms: [(x: Double, y: Double, width: Double, height: Double)] = [
        (0.15, 0.08, 0.95, 0.60), (0.80, 0.19, 1.10, 0.72),
        (0.68, 0.47, 0.92, 0.60), (0.18, 0.57, 1.10, 0.70),
        (0.22, 0.88, 1.00, 0.62), (0.84, 0.92, 1.05, 0.66)
    ]

    private static func pigmentPath(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: p(0.1, 0.42))
        path.addCurve(to: p(0.57, 0.04), control1: p(-0.1, 0.04), control2: p(0.31, 0.17))
        path.addCurve(to: p(0.94, 0.53), control1: p(0.88, -0.07), control2: p(0.78, 0.31))
        path.addCurve(to: p(0.53, 0.93), control1: p(1.19, 0.82), control2: p(0.75, 1.03))
        path.addCurve(to: p(0.1, 0.42), control1: p(0.21, 0.75), control2: p(-0.15, 0.83))
        path.closeSubpath()
        return path
    }
}

extension WatercolorField {
    init(background: AppBackgroundChoice, settings: WatercolorSettings, colorScheme: ColorScheme) {
        let rgb = background.rgb ?? (colorScheme == .dark
            ? RGBColor(red: 0.08, green: 0.08, blue: 0.08)
            : RGBColor(red: 1, green: 1, blue: 1))
        if background == .system {
            // Keep the platform's native base, including its exact dark-mode color.
            #if os(macOS)
            baseColor = Color(nsColor: .windowBackgroundColor)
            #else
            baseColor = Color(uiColor: .systemBackground)
            #endif
        } else {
            baseColor = rgb.color
        }
        // Nearby tones keep the existing hue and the fully painted base intact.
        bloomColors = [
            RGBColor(red: 1, green: 1, blue: 1).composited(over: rgb, opacity: 0.28).color,
            RGBColor(red: 0, green: 0, blue: 0).composited(over: rgb, opacity: 0.22).color
        ]
        if rgb.relativeLuminance > 0.6 {
            pigmentLight = RGBColor(red: 1, green: 0.99, blue: 0.92).composited(over: rgb, opacity: 0.5).color
            pigmentDark = RGBColor(red: 0.70, green: 0.47, blue: 0.20).composited(over: rgb, opacity: 0.55).color
        } else {
            pigmentLight = RGBColor(red: 0.70, green: 0.75, blue: 0.67).composited(over: rgb, opacity: 0.32).color
            pigmentDark = RGBColor(red: 0.03, green: 0.06, blue: 0.05).composited(over: rgb, opacity: 0.30).color
        }
        self.settings = settings
    }
}

/// The bundled bitmap is generated offline; each app launch only decodes it once.
private enum PaintedPigmentMap {
    static let image: CGImage? = {
        guard let url = Bundle.main.url(forResource: "AppearanceLabBrushTexture", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0,
            [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }()

    static let masks: (light: CGImage?, dark: CGImage?) = {
        guard let image else { return (nil, nil) }
        let side = 1024
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let format = CGImageAlphaInfo.premultipliedLast.rawValue
        var source = [UInt8](repeating: 0, count: side * side * 4)
        let drew = source.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: colorSpace, bitmapInfo: format) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drew else { return (nil, nil) }
        let average = stride(from: 0, to: source.count, by: 4).reduce(0.0) { $0 + Double(source[$1]) } / Double(side * side)
        func densityMask(_ sign: Double) -> CGImage? {
            var pixels = [UInt8](repeating: 0, count: source.count)
            for offset in stride(from: 0, to: source.count, by: 4) {
                let variation = (Double(source[offset]) - average) / 255 * sign * 7
                let alpha = UInt8(min(max(variation, 0), 1) * 255)
                pixels[offset] = alpha
                pixels[offset + 1] = alpha
                pixels[offset + 2] = alpha
                pixels[offset + 3] = alpha
            }
            guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
            return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: side * 4, space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: format),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        return (densityMask(1), densityMask(-1))
    }()
}
