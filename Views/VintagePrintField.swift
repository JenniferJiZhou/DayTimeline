import SwiftUI
import ImageIO

/// A static ink-on-paper study. It never replaces the imported color or generates noise per frame.
struct VintagePrintField: View {
    var baseColor: Color
    var baseRGB: RGBColor
    var settings: VintagePrintSettings

    init(background: AppBackgroundChoice, settings: VintagePrintSettings, colorScheme: ColorScheme) {
        // Reuse the existing native/system color resolution without its watercolor layers.
        baseColor = WatercolorField(background: background, settings: WatercolorSettings(intensity: 0),
                                    colorScheme: colorScheme).baseColor
        baseRGB = background.rgb ?? (colorScheme == .dark
            ? RGBColor(red: 0.08, green: 0.08, blue: 0.08)
            : RGBColor(red: 1, green: 1, blue: 1))
        self.settings = settings
    }

    var body: some View {
        baseColor.overlay {
            VintagePrintInkOverlay(baseRGB: baseRGB, settings: settings)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Transparent ink variation can also sit behind card text, retaining category colors and legibility.
struct VintagePrintInkOverlay: View {
    var baseRGB: RGBColor
    var settings: VintagePrintSettings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.displayScale) private var displayScale

    private var paper: Color {
        RGBColor(red: 0.95, green: 0.93, blue: 0.88)
            .composited(over: baseRGB, opacity: baseRGB.relativeLuminance > 0.6 ? 0.7 : 0.42).color
    }
    private var ink: Color {
        RGBColor(red: 0.02, green: 0.025, blue: 0.03)
            .composited(over: baseRGB, opacity: 0.32).color
    }

    var body: some View {
        ZStack {
            if !reduceTransparency && (settings.effectiveInkOpacity > 0 || settings.effectiveGrainOpacity > 0) {
                // Broader inking also widens its soft transitions; keep paper grain at its original size.
                layer(VintagePrintTexture.masks.inkLight, color: paper, opacity: settings.effectiveInkOpacity, spatialScale: 4)
                layer(VintagePrintTexture.masks.inkDark, color: ink, opacity: settings.effectiveInkOpacity, spatialScale: 4)
                layer(VintagePrintTexture.masks.grainLight, color: paper, opacity: settings.effectiveGrainOpacity)
                layer(VintagePrintTexture.masks.grainDark, color: ink, opacity: settings.effectiveGrainOpacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func layer(_ mask: CGImage?, color: Color, opacity: Double, spatialScale: CGFloat = 1) -> some View {
        if let mask, opacity > 0 {
            color.opacity(opacity).mask {
                Canvas { context, size in
                    let requestedSide = CGFloat(mask.width) / 2 * min(max(settings.scale, 0.5), 2) * spatialScale
                    let pixelsPerPoint = max(displayScale, 1)
                    // Fractional image edges can leave antialiased hairlines even when mirrored.
                    let tileSide = (requestedSide * pixelsPerPoint).rounded() / pixelsPerPoint
                    let image = context.resolve(Image(decorative: mask, scale: 1).interpolation(.medium))
                    let columns = Int(ceil(size.width / tileSide))
                    let rows = Int(ceil(size.height / tileSide))
                    // The generated scan's opposite edges don't match. Reflect neighbors so
                    // the same edge meets itself, without changing grain size or caching an atlas.
                    for row in 0..<rows {
                        for column in 0..<columns {
                            let flipX = column.isMultiple(of: 2) ? 1.0 : -1.0
                            let flipY = row.isMultiple(of: 2) ? 1.0 : -1.0
                            var tile = context
                            tile.translateBy(x: CGFloat(column) * tileSide + (flipX < 0 ? tileSide : 0),
                                             y: CGFloat(row) * tileSide + (flipY < 0 ? tileSide : 0))
                            tile.scaleBy(x: flipX, y: flipY)
                            tile.draw(image, in: CGRect(x: 0, y: 0, width: tileSide, height: tileSide))
                        }
                    }
                }
            }
        }
    }
}

/// Decode once and split the scanned material into broad inking and fine paper/ink grain.
/// Summed-area smoothing is linear in pixel count; the four cached masks total about 9 MB.
enum VintagePrintTexture {
    struct Masks {
        var inkLight: CGImage?
        var inkDark: CGImage?
        var grainLight: CGImage?
        var grainDark: CGImage?
    }

    static let masks: Masks = {
        guard let url = Bundle.main.url(forResource: "AppearanceLabPrintTexture", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 768,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return Masks() }
        let side = 768
        let space = CGColorSpaceCreateDeviceRGB()
        let format = CGImageAlphaInfo.premultipliedLast.rawValue
        var sourcePixels = [UInt8](repeating: 0, count: side * side * 4)
        let drew = sourcePixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: space, bitmapInfo: format) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drew else { return Masks() }
        let gray = (0..<(side * side)).map { Double(sourcePixels[$0 * 4]) / 255 }
        let mean = gray.reduce(0, +) / Double(gray.count)
        func smoothed(_ values: [Double]) -> [Double] {
            let stride = side + 1
            var summed = [Double](repeating: 0, count: stride * stride)
            for y in 0..<side {
                var rowSum = 0.0
                for x in 0..<side {
                    rowSum += values[y * side + x]
                    summed[(y + 1) * stride + x + 1] = rowSum + summed[y * stride + x + 1]
                }
            }
            var result = [Double](repeating: 0, count: values.count)
            for y in 0..<side {
                for x in 0..<side {
                    let x0 = max(x - 14, 0), x1 = min(x + 15, side)
                    let y0 = max(y - 14, 0), y1 = min(y + 15, side)
                    result[y * side + x] = (summed[y1 * stride + x1] - summed[y0 * stride + x1]
                                         - summed[y1 * stride + x0] + summed[y0 * stride + x0])
                                         / Double((x1 - x0) * (y1 - y0))
                }
            }
            return result
        }
        let localMean = smoothed(gray)
        // A second cached pass rounds off the box-like ink edges, without blurring the grain.
        let broad = smoothed(localMean).map { ($0 - mean) * 7 }
        let fine = gray.indices.map { (gray[$0] - localMean[$0]) * 12 }
        func mask(_ values: [Double], sign: Double) -> CGImage? {
            var pixels = [UInt8](repeating: 0, count: side * side * 4)
            for index in values.indices {
                let alpha = UInt8(min(max(values[index] * sign, 0), 1) * 255)
                for channel in 0..<4 { pixels[index * 4 + channel] = alpha }
            }
            guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
            return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: side * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: format),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        return Masks(inkLight: mask(broad, sign: 1), inkDark: mask(broad, sign: -1),
                     grainLight: mask(fine, sign: 1), grainDark: mask(fine, sign: -1))
    }()
}
