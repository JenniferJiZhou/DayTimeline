import CoreGraphics

enum SessionSurfaceState: Equatable {
    case actual
    case planned
}

enum SessionSurfaceDetail: Equatable {
    case minimal
    case gradient
    case full
}

enum SessionForegroundTone: Equatable {
    case light
    case dark
}

struct SessionTextureParameters: Equatable {
    let primaryX: Double
    let primaryY: Double
    let secondaryX: Double
    let secondaryY: Double
    let grainPhase: Double
}

enum TimelineBlockPresentationPolicy {
    static func titleLineLimit(forHeight height: CGFloat) -> Int {
        if height >= 104 {
            return 3
        }

        if height >= 76 {
            return 2
        }

        return 1
    }

    static func showsTime(forHeight height: CGFloat) -> Bool {
        height >= 38
    }

    static func showsLocation(forHeight height: CGFloat) -> Bool {
        height >= 76
    }

    static func backgroundOpacity(
        state: SessionSurfaceState,
        background: AppBackgroundChoice
    ) -> Double {
        switch background {
        case .system:
            state == .actual ? 0.66 : 0.45
        case .darkGreen, .midnightGreen, .neonNavy, .navyBlue, .skyBlue, .seaBlue, .blackArmor:
            state == .actual ? 0.74 : 0.53
        case .mossGreen, .beige, .boneWhite:
            state == .actual ? 0.63 : 0.42
        case .rosyBrown, .demitasse:
            state == .actual ? 0.70 : 0.49
        case .darkSoul:
            state == .actual ? 0.71 : 0.50
        }
    }

    static func surfaceDetail(
        forHeight height: CGFloat,
        reduceTransparency: Bool
    ) -> SessionSurfaceDetail {
        if height < 28 {
            return .minimal
        }

        if reduceTransparency || height < 64 {
            return .gradient
        }

        return .full
    }

    static func textureHash(for identifier: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in identifier.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }

    static func textureParameters(for identifier: String) -> SessionTextureParameters {
        let hash = textureHash(for: identifier)

        func unit(_ shift: UInt64) -> Double {
            Double((hash >> shift) & 0xFFF) / 4095
        }

        return SessionTextureParameters(
            primaryX: unit(0),
            primaryY: unit(12),
            secondaryX: unit(24),
            secondaryY: unit(36),
            grainPhase: unit(48)
        )
    }

    static func foregroundTone(
        categoryRGB: RGBColor,
        opacity: Double,
        canvasRGB: RGBColor?
    ) -> SessionForegroundTone {
        foregroundTone(
            categoryRGB: categoryRGB,
            opacity: opacity,
            canvasRGBs: canvasRGB.map { [$0] } ?? []
        )
    }

    static func foregroundTone(
        categoryRGB: RGBColor,
        opacity: Double,
        canvasRGBs: [RGBColor]
    ) -> SessionForegroundTone {
        let renderedColors = canvasRGBs.isEmpty
            ? [categoryRGB]
            : canvasRGBs.map { categoryRGB.composited(over: $0, opacity: opacity) }

        let minimumDarkContrast = renderedColors.map {
            ($0.relativeLuminance + 0.05) / 0.05
        }.min() ?? 0
        let minimumLightContrast = renderedColors.map {
            1.05 / ($0.relativeLuminance + 0.05)
        }.min() ?? 0

        return minimumDarkContrast >= minimumLightContrast ? .dark : .light
    }

    static func foregroundRGB(
        categoryRGB: RGBColor,
        opacity: Double,
        backgrounds: [AppBackgroundChoice]
    ) -> RGBColor {
        let canvasColors = backgrounds.compactMap(\.rgb)
        let renderedColors = canvasColors.isEmpty
            ? [categoryRGB]
            : canvasColors.map { categoryRGB.composited(over: $0, opacity: opacity) }
        let configuredCandidates = backgrounds.compactMap { background in
            background.foregroundHex.flatMap(RGBColor.init(hex:))
        }
        let candidates = configuredCandidates.isEmpty
            ? backgrounds.compactMap(\.resolvedForegroundRGB)
            : configuredCandidates

        if let bestCandidate = candidates.max(by: { lhs, rhs in
            minimumContrast(of: lhs, against: renderedColors)
                < minimumContrast(of: rhs, against: renderedColors)
        }) {
            return bestCandidate
        }

        let tone = foregroundTone(
            categoryRGB: categoryRGB,
            opacity: opacity,
            canvasRGBs: canvasColors
        )
        return RGBColor(hex: tone == .dark ? "#000000" : "#FFFFFF")!
    }

    private static func minimumContrast(
        of foreground: RGBColor,
        against backgrounds: [RGBColor]
    ) -> Double {
        backgrounds.map { background in
            let lighter = max(foreground.relativeLuminance, background.relativeLuminance)
            let darker = min(foreground.relativeLuminance, background.relativeLuminance)
            return (lighter + 0.05) / (darker + 0.05)
        }.min() ?? 0
    }
}
