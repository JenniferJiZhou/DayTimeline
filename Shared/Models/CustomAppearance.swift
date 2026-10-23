import Foundation
import SwiftUI

struct RGBColor: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(hex: String) {
        let normalized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count == 7, normalized.first == "#" else {
            return nil
        }

        let digits = String(normalized.dropFirst())
        guard let value = UInt64(digits, radix: 16) else {
            return nil
        }

        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }

    func squaredDistance(to other: RGBColor) -> Double {
        let redDelta = red - other.red
        let greenDelta = green - other.green
        let blueDelta = blue - other.blue
        return redDelta * redDelta + greenDelta * greenDelta + blueDelta * blueDelta
    }

    func composited(over background: RGBColor, opacity: Double) -> RGBColor {
        let alpha = min(max(opacity, 0), 1)
        return RGBColor(
            red: red * alpha + background.red * (1 - alpha),
            green: green * alpha + background.green * (1 - alpha),
            blue: blue * alpha + background.blue * (1 - alpha)
        )
    }

    var relativeLuminance: Double {
        0.2126 * Self.linearized(red)
            + 0.7152 * Self.linearized(green)
            + 0.0722 * Self.linearized(blue)
    }

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    private static func linearized(_ channel: Double) -> Double {
        if channel <= 0.04045 {
            return channel / 12.92
        }

        return pow((channel + 0.055) / 1.055, 2.4)
    }
}

extension Color {
    init?(hexRGB: String) {
        guard let rgb = RGBColor(hex: hexRGB) else {
            return nil
        }

        self = rgb.color
    }
}

struct AppearanceColorSwatch: Identifiable, Equatable {
    let name: String
    let hex: String

    var id: String { hex }

    var rgb: RGBColor {
        guard let value = RGBColor(hex: hex) else {
            preconditionFailure("Invalid built-in appearance color: \(hex)")
        }
        return value
    }

    var color: Color { rgb.color }
}

enum SessionSurfaceStyle: String, CaseIterable, Identifiable {
    case clean
    case ember

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .clean:
            "Clean"
        case .ember:
            "Ember"
        }
    }

    var detailText: String {
        switch self {
        case .clean:
            "Flat, quiet color blocks"
        case .ember:
            "Layered glow and subtle texture"
        }
    }

    static func resolved(rawValue: String?) -> SessionSurfaceStyle {
        rawValue.flatMap(SessionSurfaceStyle.init(rawValue:)) ?? .clean
    }
}

enum CategoryTheme: String, CaseIterable, Identifiable {
    case `default`
    case modernEarth
    case auroraEmber
    case electricBloom
    case gradientFamilies

    static let presetRoles = [
        "lightPink", "pink", "orange", "yellow", "lightGreen",
        "green", "teal", "blue", "deepBlue", "purple",
    ]

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .default: "Default"
        case .modernEarth: "Modern Earth"
        case .auroraEmber: "Aurora Ember"
        case .electricBloom: "Electric Bloom"
        case .gradientFamilies: "Gradient Families"
        }
    }

    var swatches: [AppearanceColorSwatch] {
        swatches(prefersLightBackground: true)
    }

    func swatches(prefersLightBackground: Bool) -> [AppearanceColorSwatch] {
        switch self {
        case .default:
            [
                .init(name: "Light Pink", hex: "#FFABC7"),
                .init(name: "Pink", hex: "#FF2D55"),
                .init(name: "Orange", hex: "#FF9500"),
                .init(name: "Yellow", hex: "#FFCC00"),
                .init(name: "Light Green", hex: "#94DB75"),
                .init(name: "Green", hex: "#34C759"),
                .init(name: "Teal", hex: "#30B0C7"),
                .init(name: "Blue", hex: "#007AFF"),
                .init(name: "Deep Blue", hex: "#143DAE"),
                .init(name: "Purple", hex: "#AF52DE"),
            ]
        case .modernEarth:
            [
                .init(name: "Cream", hex: "#F2E9D8"),
                .init(name: "Slate Blue", hex: "#59718A"),
                .init(name: "Teal", hex: "#2F6F6D"),
                .init(name: "Terracotta", hex: "#E07A47"),
                .init(name: "Mustard", hex: "#D4A72C"),
                .init(name: "Sage Green", hex: "#8FA68F"),
                .init(name: "Dusty Rose", hex: "#C47C8A"),
                .init(name: "Deep Plum", hex: "#5B3462"),
                .init(name: "Charcoal", hex: "#303238"),
                .init(name: "Soft Lavender", hex: "#A58FA6"),
            ]
        case .auroraEmber:
            [
                .init(name: "Midnight Ink", hex: "#07161B"),
                .init(name: "Deep Teal", hex: "#0D3336"),
                .init(name: "Petrol", hex: "#17545A"),
                .init(name: "Ocean Teal", hex: "#2B7378"),
                .init(name: "Mist Cyan", hex: "#86BEC1"),
                .init(name: "Warm Sand", hex: "#D2AF78"),
                .init(name: "Apricot Glow", hex: "#F3A066"),
                .init(name: "Ember Orange", hex: "#E9653F"),
                .init(name: "Coral Flare", hex: "#F05F50"),
                .init(name: "Electric Indigo", hex: "#4C46C8"),
            ]
        case .electricBloom:
            [
                .init(name: "Tiger Flame", hex: "#FE6237"),
                .init(name: "Sunflower Gold", hex: "#FFB62E"),
                .init(name: "Maya Blue", hex: "#7CC3FF"),
                .init(name: "Electric Sapphire", hex: "#4164FF"),
                .init(name: "Hot Coral", hex: "#FF6B75"),
                .init(name: "Orchid Violet", hex: "#8B5CF6"),
                .init(name: "Aqua Mint", hex: "#38D4C5"),
                .init(name: "Emerald Pulse", hex: "#35A76F"),
                .init(name: "Midnight Blue", hex: "#18254A"),
                .init(name: "Cloud Silver", hex: "#AAB8C8"),
            ]
        case .gradientFamilies:
            CategoryColorFamily.allCases.map { family in
                AppearanceColorSwatch(
                    name: family.displayName,
                    hex: family.parentHex(prefersLightBackground: prefersLightBackground)
                )
            }
        }
    }

    static func resolved(rawValue: String?) -> CategoryTheme {
        rawValue.flatMap(CategoryTheme.init(rawValue:)) ?? .default
    }

    func mappedHex(forPresetRole role: String) -> String? {
        if self == .gradientFamilies,
           let roleIndex = Self.presetRoles.firstIndex(where: {
               $0.caseInsensitiveCompare(role) == .orderedSame
           }) {
            // Legacy role names keep their original mapping as new families are added.
            let legacyFamilies: [CategoryColorFamily] = [
                .gradient01, .gradient02, .gradient03,
                .gradient04, .gradient05, .gradient06,
            ]
            return legacyFamilies[roleIndex % legacyFamilies.count]
                .parentHex(prefersLightBackground: true)
        }

        return mappedSwatchesByRole[role.lowercased()]?.hex
    }

    func color(forPresetRole role: String) -> Color? {
        mappedHex(forPresetRole: role).flatMap(Color.init(hexRGB:))
    }

    private var mappedSwatchesByRole: [String: AppearanceColorSwatch] {
        var available = Array(swatches.enumerated())
        var result: [String: AppearanceColorSwatch] = [:]

        for (roleIndex, role) in Self.presetRoles.enumerated() {
            let reference = Self.defaultReferenceColors[roleIndex]
            guard let best = available.min(by: { lhs, rhs in
                let lhsDistance = reference.squaredDistance(to: lhs.element.rgb)
                let rhsDistance = reference.squaredDistance(to: rhs.element.rgb)
                if lhsDistance == rhsDistance {
                    return lhs.offset < rhs.offset
                }
                return lhsDistance < rhsDistance
            }) else {
                break
            }

            result[role.lowercased()] = best.element
            available.removeAll { $0.offset == best.offset }
        }

        return result
    }

    private static let defaultReferenceColors: [RGBColor] = CategoryTheme.default.swatches.map(\.rgb)
}

enum CategoryColorFamily: String, CaseIterable, Identifiable {
    case gradient01 = "gradientFamily01"
    case gradient02 = "gradientFamily02"
    case gradient03 = "gradientFamily03"
    case gradient04 = "gradientFamily04"
    case gradient05 = "gradientFamily05"
    case gradient06 = "gradientFamily06"
    case gradient07 = "gradientFamily07"
    case gradient08 = "gradientFamily08"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gradient01: "Color Family 01"
        case .gradient02: "Color Family 02"
        case .gradient03: "Color Family 03"
        case .gradient04: "Color Family 04"
        case .gradient05: "Color Family 05"
        case .gradient06: "Color Family 06"
        case .gradient07: "Apricot & Honey"
        case .gradient08: "Coral & Rose"
        }
    }

    var swatches: [AppearanceColorSwatch] {
        let values: [String]
        switch self {
        case .gradient01:
            values = ["#FFCEE3", "#CCB9DA", "#9AA3D2", "#678EC9", "#516AAE", "#3C4692", "#262277"]
        case .gradient02:
            values = ["#FFE28D", "#FDD796", "#FCCC9F", "#FAC1A8", "#AD8984", "#605161", "#13193D"]
        case .gradient03:
            values = ["#F9D2E4", "#C8CFD4", "#98CCC5", "#67C9B5", "#45B0A1", "#22978D", "#007E79"]
        case .gradient04:
            values = ["#FFE28D", "#B5CEA3", "#6BBBB9", "#21A7CF", "#5DC4DD", "#98E2EC", "#D4FFFA"]
        case .gradient05:
            values = ["#FEDFCB", "#AFB78F", "#5F9052", "#106816", "#5F865D", "#ADA4A4", "#FCC2EB"]
        case .gradient06:
            values = ["#FEDFCB", "#BC9DAF", "#7B5C93", "#391A77", "#7A529E", "#BB8AC4", "#FCC2EB"]
        case .gradient07:
            values = ["#8F5B38", "#DFC05E", "#E9AF5D", "#DC9342", "#B9793C", "#9EAD90", "#73808A"]
        case .gradient08:
            values = ["#F8DED3", "#D5CBB8", "#E39A86", "#D87868", "#A86F83", "#9B87B4", "#69717B"]
        }

        return values.enumerated().map { index, hex in
            AppearanceColorSwatch(name: "\(displayName) · \(index + 1)", hex: hex)
        }
    }

    var subcategoryColorNames: [String] {
        swatches.indices.map { "\(rawValue).child.\($0 + 1)" }
    }

    static func assigned(toTopLevelIndex index: Int) -> CategoryColorFamily {
        let families = allCases
        let normalizedIndex = ((index % families.count) + families.count) % families.count
        return families[normalizedIndex]
    }

    func parentHex(prefersLightBackground: Bool) -> String {
        swatches[prefersLightBackground ? 2 : 3].hex
    }

    static func family(for colorName: String) -> CategoryColorFamily? {
        let normalized = colorName.trimmingCharacters(in: .whitespacesAndNewlines)
        return allCases.first { family in
            normalized.caseInsensitiveCompare(family.rawValue) == .orderedSame
                || normalized.lowercased().hasPrefix("\(family.rawValue.lowercased()).child.")
        }
    }

    static func hex(
        for colorName: String,
        prefersLightBackground: Bool
    ) -> String? {
        guard let family = family(for: colorName) else { return nil }
        let normalized = colorName.lowercased()
        let childPrefix = "\(family.rawValue.lowercased()).child."

        if normalized.hasPrefix(childPrefix),
           let oneBasedIndex = Int(normalized.dropFirst(childPrefix.count)),
           family.swatches.indices.contains(oneBasedIndex - 1) {
            return family.swatches[oneBasedIndex - 1].hex
        }

        return family.parentHex(prefersLightBackground: prefersLightBackground)
    }
}

enum CalendarHeaderSurfaceStyle: Equatable {
    case systemSecondary
    case solid(RGBColor)
}

enum AppBackgroundChoice: String, CaseIterable, Identifiable {
    case system
    case darkGreen
    case mossGreen
    case beige
    case rosyBrown
    case midnightGreen
    case neonNavy
    case navyBlue
    // Retain the saved identifier for the original blue when renaming it.
    case skyBlue = "seaBlue"
    case seaBlue = "oceanBlue"
    case boneWhite
    case blackArmor
    case demitasse
    case darkSoul

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system:
            "None"
        case .darkGreen:
            "Dark Green"
        case .mossGreen:
            "Moss Green"
        case .beige:
            "Beige"
        case .rosyBrown:
            "Rosy Brown"
        case .midnightGreen:
            "Midnight Green"
        case .neonNavy:
            "Neon Navy"
        case .navyBlue:
            "Navy Blue"
        case .skyBlue:
            "Sky Blue"
        case .seaBlue:
            "Sea Blue"
        case .boneWhite:
            "Bone White"
        case .blackArmor:
            "Black Armor"
        case .demitasse:
            "Demitasse"
        case .darkSoul:
            "Dark Soul"
        }
    }

    var hex: String? {
        switch self {
        case .system:
            nil
        case .darkGreen:
            "#0A3323"
        case .mossGreen:
            "#839958"
        case .beige:
            "#F7F4D5"
        case .rosyBrown:
            "#D3968C"
        case .midnightGreen:
            "#105666"
        case .neonNavy:
            "#131940"
        case .navyBlue:
            "#153C5C"
        case .skyBlue:
            "#4D749F"
        case .seaBlue:
            "#3E6491"
        case .boneWhite:
            "#D6D1C0"
        case .blackArmor:
            "#030303"
        case .demitasse:
            "#40342B"
        case .darkSoul:
            "#515159"
        }
    }

    var tintColor: Color? {
        rgb?.color
    }

    var foregroundHex: String? {
        switch self {
        case .darkGreen:
            "#839958"
        case .mossGreen:
            "#105666"
        case .beige:
            "#839958"
        case .rosyBrown:
            "#F7F4D5"
        case .midnightGreen:
            "#D3968C"
        case .system, .neonNavy, .navyBlue, .skyBlue, .seaBlue, .boneWhite, .blackArmor, .demitasse, .darkSoul:
            nil
        }
    }

    var foregroundColor: Color? {
        foregroundHex.flatMap(Color.init(hexRGB:))
    }

    var resolvedForegroundRGB: RGBColor? {
        if let foregroundHex {
            return RGBColor(hex: foregroundHex)
        }

        guard let rgb else {
            return nil
        }
        return RGBColor(hex: rgb.relativeLuminance >= 0.45 ? "#000000" : "#FFFFFF")
    }

    var resolvedForegroundColor: Color? {
        resolvedForegroundRGB?.color
    }

    var rgb: RGBColor? {
        hex.flatMap(RGBColor.init(hex:))
    }

    var calendarColorScheme: ColorScheme? {
        guard let hex, let rgb = RGBColor(hex: hex) else {
            return nil
        }

        if let foregroundHex,
           let foregroundRGB = RGBColor(hex: foregroundHex) {
            return foregroundRGB.relativeLuminance < rgb.relativeLuminance ? .light : .dark
        }

        return rgb.relativeLuminance >= 0.45 ? .light : .dark
    }

    var calendarHeaderSurfaceStyle: CalendarHeaderSurfaceStyle {
        guard let rgb else {
            return .systemSecondary
        }
        return .solid(rgb)
    }

    static func resolved(rawValue: String?) -> AppBackgroundChoice {
        rawValue.flatMap(AppBackgroundChoice.init(rawValue:)) ?? .system
    }
}

enum TimelineTemporalBackgroundChoice: String, CaseIterable, Identifiable {
    case off
    case navyBlueBeige
    case seaBlueBeige
    case midnightGreenBeige
    case midnightGreenRosyBrown
    case midnightGreenBoneWhite
    case beigeRosyBrown
    case darkGreenMossGreen
    case darkSoulBoneWhite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: "Off"
        case .navyBlueBeige: "Navy Blue → Beige"
        case .seaBlueBeige: "Sea Blue → Beige"
        case .midnightGreenBeige: "Midnight Green → Beige"
        case .midnightGreenRosyBrown: "Midnight Green → Rosy Brown"
        case .midnightGreenBoneWhite: "Midnight Green → Bone White"
        case .beigeRosyBrown: "Beige → Rosy Brown"
        case .darkGreenMossGreen: "Dark Green → Moss Green"
        case .darkSoulBoneWhite: "Dark Soul → Bone White"
        }
    }

    var pastBackground: AppBackgroundChoice? {
        switch self {
        case .off: nil
        case .navyBlueBeige:
            .navyBlue
        case .seaBlueBeige:
            .seaBlue
        case .midnightGreenBeige, .midnightGreenRosyBrown, .midnightGreenBoneWhite:
            .midnightGreen
        case .beigeRosyBrown:
            .beige
        case .darkGreenMossGreen:
            .darkGreen
        case .darkSoulBoneWhite:
            .darkSoul
        }
    }

    var futureBackground: AppBackgroundChoice? {
        switch self {
        case .off: nil
        case .navyBlueBeige, .seaBlueBeige, .midnightGreenBeige:
            .beige
        case .midnightGreenRosyBrown, .beigeRosyBrown:
            .rosyBrown
        case .midnightGreenBoneWhite, .darkSoulBoneWhite:
            .boneWhite
        case .darkGreenMossGreen:
            .mossGreen
        }
    }

    func counterpart(to background: AppBackgroundChoice) -> AppBackgroundChoice? {
        if background == pastBackground {
            return futureBackground
        }
        if background == futureBackground {
            return pastBackground
        }
        return nil
    }

    static func resolved(rawValue: String?) -> TimelineTemporalBackgroundChoice {
        rawValue.flatMap(Self.init(rawValue:)) ?? .off
    }
}

enum TimelineTemporalBackgroundPolicy {
    static func pastFraction(
        for day: Date,
        comparedTo now: Date,
        calendar: Calendar = .current
    ) -> Double {
        guard let dayInterval = calendar.dateInterval(of: .day, for: day) else {
            return 0
        }
        if now <= dayInterval.start { return 0 }
        if now >= dayInterval.end { return 1 }

        let components = calendar.dateComponents([.hour, .minute, .second], from: now)
        let elapsedMinutes = Double(components.hour ?? 0) * 60
            + Double(components.minute ?? 0)
            + Double(components.second ?? 0) / 60
        return min(max(elapsedMinutes / (24 * 60), 0), 1)
    }
}

struct CalendarControlPalette: Equatable {
    var accent: RGBColor
    var onAccent: RGBColor

    /// Sheets use their own system surface, not the color behind the canvas.
    func onSystemSurface(_ scheme: ColorScheme) -> Self {
        let accentIsLighter = accent.relativeLuminance >= onAccent.relativeLuminance
        let needsLighter = scheme == .dark
        return accentIsLighter == needsLighter ? self : Self(accent: onAccent, onAccent: accent)
    }
}

enum CalendarBackgroundPolicy {
    static func controlPalette(
        selectedBackground: AppBackgroundChoice,
        temporalBackground: TimelineTemporalBackgroundChoice,
        systemColorScheme: ColorScheme
    ) -> CalendarControlPalette? {
        let effective = effectiveBackground(selectedBackground: selectedBackground,
            temporalBackground: temporalBackground, systemColorScheme: systemColorScheme)
        guard let background = effective.rgb,
              let foreground = foregroundRGB(for: effective, selectedBackground: selectedBackground,
                temporalBackground: temporalBackground) else { return nil }
        return CalendarControlPalette(accent: foreground, onAccent: background)
    }

    static func headerOpacity(reduceTransparency: Bool) -> Double {
        reduceTransparency ? 1 : 0.932
    }

    /// Only the Calendar tab adopts its canvas color in the macOS window toolbar.
    static func windowToolbarBackground(
        isCalendarActive: Bool,
        selectedBackground: AppBackgroundChoice,
        temporalBackground: TimelineTemporalBackgroundChoice,
        systemColorScheme: ColorScheme
    ) -> AppBackgroundChoice? {
        guard isCalendarActive else { return nil }
        let choice = effectiveBackground(selectedBackground: selectedBackground,
                                         temporalBackground: temporalBackground,
                                         systemColorScheme: systemColorScheme)
        return choice.rgb == nil ? nil : choice
    }

    static func backgroundAfterSelectingTemporal(
        _ temporalBackground: TimelineTemporalBackgroundChoice,
        currentBackground: AppBackgroundChoice
    ) -> AppBackgroundChoice {
        temporalBackground == .off ? currentBackground : .system
    }

    static func effectiveBackground(
        selectedBackground: AppBackgroundChoice,
        temporalBackground: TimelineTemporalBackgroundChoice,
        systemColorScheme: ColorScheme
    ) -> AppBackgroundChoice {
        guard selectedBackground == .system,
              let past = temporalBackground.pastBackground,
              let future = temporalBackground.futureBackground,
              let pastRGB = past.rgb,
              let futureRGB = future.rgb else {
            return selectedBackground
        }

        let pastIsLighter = pastRGB.relativeLuminance >= futureRGB.relativeLuminance
        switch systemColorScheme {
        case .light:
            return pastIsLighter ? past : future
        case .dark:
            return pastIsLighter ? future : past
        @unknown default:
            return selectedBackground
        }
    }

    static func background(
        at moment: Date,
        comparedTo now: Date,
        selectedBackground: AppBackgroundChoice,
        temporalBackground: TimelineTemporalBackgroundChoice
    ) -> AppBackgroundChoice {
        guard selectedBackground == .system else {
            return selectedBackground
        }
        guard let past = temporalBackground.pastBackground,
              let future = temporalBackground.futureBackground else {
            return .system
        }
        return moment < now ? past : future
    }

    static func foregroundRGB(
        for background: AppBackgroundChoice,
        selectedBackground: AppBackgroundChoice,
        temporalBackground: TimelineTemporalBackgroundChoice
    ) -> RGBColor? {
        if selectedBackground == .system,
           let counterpart = temporalBackground.counterpart(to: background) {
            return counterpart.rgb
        }
        return selectedBackground.resolvedForegroundRGB
    }

    static func foregroundRGB(
        at moment: Date,
        comparedTo now: Date,
        selectedBackground: AppBackgroundChoice,
        temporalBackground: TimelineTemporalBackgroundChoice
    ) -> RGBColor? {
        let activeBackground = background(
            at: moment,
            comparedTo: now,
            selectedBackground: selectedBackground,
            temporalBackground: temporalBackground
        )
        return foregroundRGB(
            for: activeBackground,
            selectedBackground: selectedBackground,
            temporalBackground: temporalBackground
        )
    }

    static func sessionTextBackgrounds(
        from start: Date,
        to end: Date,
        comparedTo now: Date,
        selectedBackground: AppBackgroundChoice,
        temporalBackground: TimelineTemporalBackgroundChoice
    ) -> [AppBackgroundChoice] {
        let startBackground = background(
            at: start,
            comparedTo: now,
            selectedBackground: selectedBackground,
            temporalBackground: temporalBackground
        )
        let finalVisibleMoment = end > start ? end.addingTimeInterval(-0.001) : end
        let endBackground = background(
            at: finalVisibleMoment,
            comparedTo: now,
            selectedBackground: selectedBackground,
            temporalBackground: temporalBackground
        )
        return startBackground == endBackground
            ? [startBackground]
            : [startBackground, endBackground]
    }
}

enum CustomAppearancePreferences {
    static let categoryThemeKey = "dayTimeline.categoryTheme"
    static let backgroundChoiceKey = "dayTimeline.appBackground"
    static let temporalBackgroundChoiceKey = "dayTimeline.temporalBackground"
    static let sessionSurfaceStyleKey = "dayTimeline.sessionSurfaceStyle"

    static var selectedCategoryTheme: CategoryTheme {
        CategoryTheme.resolved(
            rawValue: UserDefaults.standard.string(forKey: categoryThemeKey)
        )
    }

    static var selectedBackgroundChoice: AppBackgroundChoice {
        AppBackgroundChoice.resolved(
            rawValue: UserDefaults.standard.string(forKey: backgroundChoiceKey)
        )
    }

    static var selectedTemporalBackgroundChoice: TimelineTemporalBackgroundChoice {
        TimelineTemporalBackgroundChoice.resolved(
            rawValue: UserDefaults.standard.string(forKey: temporalBackgroundChoiceKey)
        )
    }

    static var selectedSessionSurfaceStyle: SessionSurfaceStyle {
        SessionSurfaceStyle.resolved(
            rawValue: UserDefaults.standard.string(forKey: sessionSurfaceStyleKey)
        )
    }
}
