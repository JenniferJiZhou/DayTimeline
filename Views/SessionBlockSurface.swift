import SwiftUI

struct SessionBlockSurface: View {
    let categoryColor: Color
    let categoryRGB: RGBColor?
    let state: SessionSurfaceState
    let style: SessionSurfaceStyle
    let background: AppBackgroundChoice
    var alternateBackground: AppBackgroundChoice? = nil
    var foregroundRGBOverride: RGBColor? = nil
    let stableIdentifier: String
    let height: CGFloat
    let cornerRadius: CGFloat
    var offTaskBands: [OffTaskBand] = []

    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency

    var foregroundColor: Color {
        if let foregroundRGBOverride {
            return foregroundRGBOverride.color
        }
        guard let categoryRGB else {
            return .white
        }

        let backgrounds = [background, alternateBackground].compactMap { $0 }
        return TimelineBlockPresentationPolicy.foregroundRGB(
            categoryRGB: categoryRGB,
            opacity: opacity,
            backgrounds: backgrounds
        ).color
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let detail = TimelineBlockPresentationPolicy.surfaceDetail(
                forHeight: height,
                reduceTransparency: reduceTransparency
            )

            ZStack {
                shape.fill(categoryColor.opacity(opacity))

                if style == .ember {
                    if detail != .minimal {
                        emberGradient
                    }

                    if detail == .full {
                        glowLayer(size: size)
                        grainLayer(size: size)
                    }

                    shape.strokeBorder(
                        Color.white.opacity(state == .actual ? 0.24 : 0.11),
                        lineWidth: 0.75
                    )
                }

                if state == .actual, !offTaskBands.isEmpty {
                    OffTaskCheckerboard(color: categoryColor, bands: offTaskBands)
                }
            }
            .clipShape(shape)
        }
    }

    private var opacity: Double {
        TimelineBlockPresentationPolicy.backgroundOpacity(
            state: state,
            background: background
        )
    }

    private var emberGradient: some View {
        LinearGradient(
            colors: state == .actual
                ? [
                    categoryColor.opacity(0.58),
                    categoryColor.opacity(0.18),
                    Color.black.opacity(0.24),
                ]
                : [
                    categoryColor.opacity(0.28),
                    categoryColor.opacity(0.08),
                    Color.black.opacity(0.30),
                ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    @ViewBuilder
    private func glowLayer(size: CGSize) -> some View {
        let parameters = TimelineBlockPresentationPolicy.textureParameters(
            for: stableIdentifier
        )
        let strength = state == .actual ? 1.0 : 0.5
        let radius = max(size.width, size.height) * 0.64

        RadialGradient(
            colors: [
                Color.white.opacity(0.22 * strength),
                categoryColor.opacity(0.10 * strength),
                Color.clear,
            ],
            center: .center,
            startRadius: 0,
            endRadius: radius
        )
        .frame(width: radius * 1.7, height: radius * 1.7)
        .position(
            x: size.width * (0.18 + parameters.primaryX * 0.52),
            y: size.height * (0.12 + parameters.primaryY * 0.38)
        )
        .blendMode(.screen)

        RadialGradient(
            colors: [
                categoryColor.opacity(0.24 * strength),
                Color.black.opacity(0.08 * strength),
                Color.clear,
            ],
            center: .center,
            startRadius: 0,
            endRadius: radius * 0.82
        )
        .frame(width: radius * 1.45, height: radius * 1.45)
        .position(
            x: size.width * (0.36 + parameters.secondaryX * 0.50),
            y: size.height * (0.46 + parameters.secondaryY * 0.42)
        )
        .blendMode(.softLight)
    }

    private func grainLayer(size: CGSize) -> some View {
        Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: true) { context, _ in
            var sequence = TimelineBlockPresentationPolicy.textureHash(
                for: stableIdentifier
            )

            func nextUnit() -> Double {
                sequence = sequence &* 6_364_136_223_846_793_005
                    &+ 1_442_695_040_888_963_407
                return Double(sequence >> 11) / Double(UInt64.max >> 11)
            }

            let textureStrength = state == .actual ? 1.0 : 0.5
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 5.5))
                for index in 0..<14 {
                    let width = 14 + nextUnit() * max(size.width * 0.22, 14)
                    let height = 8 + nextUnit() * max(size.height * 0.30, 8)
                    let rect = CGRect(
                        x: size.width * nextUnit() - width / 2,
                        y: size.height * nextUnit() - height / 2,
                        width: width,
                        height: height
                    )
                    let color = index.isMultiple(of: 3)
                        ? Color.black.opacity(0.055 * textureStrength)
                        : Color.white.opacity(0.030 * textureStrength)
                    layer.fill(Path(ellipseIn: rect), with: .color(color))
                }
            }

            let grainOpacity = state == .actual ? 0.055 : 0.0275
            for _ in 0..<36 {
                let x = size.width * nextUnit()
                let y = size.height * nextUnit()
                let diameter = 0.7 + nextUnit() * 1.6
                let rect = CGRect(
                    x: x,
                    y: y,
                    width: diameter,
                    height: diameter
                )
                context.fill(
                    Path(ellipseIn: rect),
                    with: .color(.white.opacity(grainOpacity))
                )
            }
        }
        .blendMode(.softLight)
        .allowsHitTesting(false)
    }
}

/// A degree-sized grid, clipped to the annotated temporal bands. The lighter
/// squares tint the original surface rather than replacing it with white.
struct OffTaskCheckerboard: View {
    let color: Color
    var bands: [OffTaskBand] = [.init(start: 0, end: 1)]

    var body: some View {
        Canvas { context, size in
            for band in bands {
                guard band.start.isFinite, band.end.isFinite, band.start < band.end,
                      band.intensity > 0 else { continue }
                let side = CGFloat(band.cellSize)
                let bandRect = CGRect(x: 0, y: size.height * band.start,
                    width: size.width, height: size.height * (band.end - band.start))
                context.drawLayer { layer in
                    layer.clip(to: Path(bandRect))
                    for row in Int(floor(bandRect.minY / side))..<Int(ceil(bandRect.maxY / side)) {
                        for column in 0..<Int(ceil(size.width / side)) where (row + column).isMultiple(of: 2) {
                            let rect = CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side)
                            layer.fill(Path(rect), with: .color(color.opacity(0.08)),
                                style: FillStyle(antialiased: false))
                            layer.fill(Path(rect), with: .color(.white.opacity(0.38)),
                                style: FillStyle(antialiased: false))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
