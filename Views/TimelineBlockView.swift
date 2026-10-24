import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum TimelineBlockKind: Equatable {
    case actual
    case scheduled
}

enum TimelineBlockContentStyle: Equatable {
    case full
    case compact
    case minimal
}

struct ScheduledSessionOutlineShape: Shape {
    let leadingInset: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let frame = rect.insetBy(dx: 0.5, dy: 0.5)
        let availableWidth = max(0, frame.width - leadingInset)
        let radius = min(cornerRadius, frame.height / 2, availableWidth / 2)
        let openEdgeX = min(frame.minX + leadingInset, frame.maxX - radius)

        var path = Path()
        path.move(to: CGPoint(x: openEdgeX, y: frame.minY))
        path.addLine(to: CGPoint(x: frame.maxX - radius, y: frame.minY))
        path.addQuadCurve(
            to: CGPoint(x: frame.maxX, y: frame.minY + radius),
            control: CGPoint(x: frame.maxX, y: frame.minY)
        )
        path.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: frame.maxX - radius, y: frame.maxY),
            control: CGPoint(x: frame.maxX, y: frame.maxY)
        )
        path.addLine(to: CGPoint(x: openEdgeX, y: frame.maxY))
        return path
    }
}

struct TimelineBlockView: View {
    let title: String
    let category: LifeCategory
    let startTime: Date
    let endTime: Date
    let locationName: String?
    let linkedKind: LinkedTimeBlockItemKind?
    let linkedDisplayMetadata: LinkedTaskDisplayMetadata?
    let primaryColorOverride: Color?
    let primaryRGBOverride: RGBColor?
    let stableIdentifier: String
    let kind: TimelineBlockKind
    var canvasBackgroundOverride: AppBackgroundChoice? = nil
    var alternateCanvasBackgroundOverride: AppBackgroundChoice? = nil
    var sessionForegroundRGBOverride: RGBColor? = nil
    var contentStyle: TimelineBlockContentStyle = .full
    var availableHeight: CGFloat? = nil
    var showsStartMarker = false
    var offTaskBands: [OffTaskBand] = []
    var onTap: (() -> Void)?

    @AppStorage(CustomAppearancePreferences.sessionSurfaceStyleKey)
    private var sessionSurfaceStyleRawValue = SessionSurfaceStyle.clean.rawValue
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    private var categoryColor: Color {
        primaryColorOverride ?? CategoryColor.color(
            for: category.colorName,
            background: surfaceBackgroundChoice,
            systemColorScheme: systemColorScheme
        )
    }

    private var parentCategoryColor: Color {
        CategoryColor.color(
            for: category.parentColorName ?? category.colorName,
            background: surfaceBackgroundChoice,
            systemColorScheme: systemColorScheme
        )
    }

    private var categoryRGB: RGBColor? {
        primaryRGBOverride ?? CategoryColor.rgb(
            for: category.colorName,
            background: surfaceBackgroundChoice,
            systemColorScheme: systemColorScheme
        )
    }

    private var resolvedHeight: CGFloat {
        availableHeight ?? 104
    }

    var body: some View {
        HStack(spacing: 7) {
            Rectangle()
                .fill(parentCategoryColor.opacity(0.95))
                .frame(width: 7)

            HStack(spacing: 0) {
                if contentStyle != .minimal {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CategoryNameFormatting.title(title, categoryName: category.name))
                            .font(contentStyle == .compact
                                ? AppTypography.text(.caption, weight: .semibold)
                                : AppTypography.text(.subheadline, weight: .semibold))
                            .lineLimit(TimelineBlockPresentationPolicy.titleLineLimit(forHeight: resolvedHeight))

                        if TimelineBlockPresentationPolicy.showsTime(forHeight: resolvedHeight) {
                            HStack(spacing: 5) {
                                Image(systemName: category.symbolName)
                                Text(category.displayName)
                                Text("·")
                                Text(DateFormatting.sessionTimeRange(from: startTime, to: endTime, calendar: calendar, locale: locale))
                                    .font(AppTypography.number(.caption))
                                    .lineLimit(resolvedHeight >= 76 ? 4 : 2)
                            }
                            .font(AppTypography.text(.caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                            if TimelineBlockPresentationPolicy.showsLocation(forHeight: resolvedHeight),
                               let locationName,
                               !locationName.isEmpty {
                                Label(locationName, systemImage: "mappin.and.ellipse")
                                    .font(AppTypography.text(.caption))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            if resolvedHeight >= 118, let linkedDisplayMetadata {
                                Label(linkedDisplayMetadata.kindLabel, systemImage: linkedDisplayMetadata.symbolName)
                                    .font(AppTypography.text(.caption2, weight: .medium))
                                    .lineLimit(1)
                            } else if resolvedHeight >= 118, let linkedKind {
                                Label(linkedKind.linkDisplayLabel, systemImage: "link")
                                    .font(AppTypography.text(.caption2, weight: .medium))
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.vertical, resolvedHeight < 40 ? 3 : 6)
                }

                Spacer(minLength: 4)
            }
        }
        .foregroundStyle(surface.foregroundColor)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            if kind == .scheduled {
                ScheduledSessionOutlineShape(leadingInset: 7, cornerRadius: 8)
                    .stroke(
                        categoryColor.opacity(
                            selectedSessionSurfaceStyle == .ember ? 0.58 : 0.9
                        ),
                        style: StrokeStyle(lineWidth: 1, dash: [5, 3])
                    )
            }
        }
        .overlay(alignment: .top) {
            if showsStartMarker {
                Rectangle()
                    .fill(categoryColor.opacity(0.95))
                    .frame(height: 1)
                    .padding(.horizontal, 6)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture {
            onTap?()
        }
        .accessibilityElement(children: .combine)
    }

    private var selectedSessionSurfaceStyle: SessionSurfaceStyle {
        SessionSurfaceStyle.resolved(rawValue: sessionSurfaceStyleRawValue)
    }

    private var selectedBackgroundChoice: AppBackgroundChoice {
        AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue)
    }

    private var surfaceBackgroundChoice: AppBackgroundChoice {
        canvasBackgroundOverride ?? selectedBackgroundChoice
    }

    private var surface: SessionBlockSurface {
        SessionBlockSurface(
            categoryColor: categoryColor,
            categoryRGB: categoryRGB,
            state: kind == .actual ? .actual : .planned,
            style: selectedSessionSurfaceStyle,
            background: surfaceBackgroundChoice,
            alternateBackground: alternateCanvasBackgroundOverride,
            foregroundRGBOverride: sessionForegroundRGBOverride,
            stableIdentifier: stableIdentifier,
            height: resolvedHeight,
            cornerRadius: 8,
            offTaskBands: offTaskBands
        )
    }
}

struct AllDayScheduledEventRowView: View {
    let title: String
    let category: LifeCategory
    var onTap: (() -> Void)?
    var onTapAtLocation: ((CGPoint) -> Void)? = nil

    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme

    private var categoryColor: Color {
        CategoryColor.color(
            for: category.colorName,
            background: AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue),
            systemColorScheme: systemColorScheme
        )
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: category.symbolName)
                .font(.caption2.weight(.semibold))

            Text(CategoryNameFormatting.title(title, categoryName: category.name))
                .font(AppTypography.text(.caption, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(categoryColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .gesture(SpatialTapGesture().onEnded { value in
            if let onTapAtLocation {
                onTapAtLocation(value.location)
            } else {
                onTap?()
            }
        })
        .accessibilityLabel("All-day event \(CategoryNameFormatting.title(title, categoryName: category.name))")
    }
}

enum CategoryColor {
    static let softCoralRed = Color(red: 0.95, green: 0.38, blue: 0.33)

    static func color(
        for colorName: String,
        theme: CategoryTheme = CustomAppearancePreferences.selectedCategoryTheme,
        background: AppBackgroundChoice = CustomAppearancePreferences.selectedBackgroundChoice,
        systemColorScheme: ColorScheme? = nil
    ) -> Color {
        let prefersLightBackground = background.calendarColorScheme.map { $0 == .light }
            ?? systemColorScheme.map { $0 != .dark }
        if let familyHex = CategoryColorFamily.hex(
            for: colorName,
            prefersLightBackground: prefersLightBackground ?? true
        ) {
            if prefersLightBackground != nil,
               let familyColor = Color(hexRGB: familyHex) {
                return familyColor
            }

            return adaptiveFamilyColor(for: colorName)
        }

        if let customColor = CategoryCustomColor.color(from: colorName) {
            return customColor
        }

        if theme == .default, let presetColor = defaultPresetColor(for: colorName) {
            return presetColor
        }

        if let themedColor = theme.color(forPresetRole: colorName) {
            return themedColor
        }

        switch colorName.lowercased() {
        case "brown":
            return .brown
        case "cyan":
            return .cyan
        case "indigo":
            return .indigo
        case "mint":
            return .mint
        case "red":
            return softCoralRed
        default:
            return .gray
        }
    }

    static func rgb(
        for colorName: String,
        theme: CategoryTheme = CustomAppearancePreferences.selectedCategoryTheme,
        background: AppBackgroundChoice = CustomAppearancePreferences.selectedBackgroundChoice,
        systemColorScheme: ColorScheme? = nil
    ) -> RGBColor? {
        let normalized = colorName.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefersLightBackground = background.calendarColorScheme.map { $0 == .light }
            ?? systemColorScheme.map { $0 != .dark }
        if let familyHex = CategoryColorFamily.hex(
            for: normalized,
            prefersLightBackground: prefersLightBackground ?? true
        ) {
            return RGBColor(hex: familyHex)
        }

        if normalized.lowercased().hasPrefix("custom:#") {
            return RGBColor(hex: String(normalized.dropFirst("custom:".count)))
        }

        if let mappedHex = theme.mappedHex(forPresetRole: normalized) {
            return RGBColor(hex: mappedHex)
        }

        return legacyRGB[normalized.lowercased()]
    }

    private static let legacyRGB: [String: RGBColor] = [
        "brown": RGBColor(hex: "#A2845E")!,
        "cyan": RGBColor(hex: "#32ADE6")!,
        "indigo": RGBColor(hex: "#5856D6")!,
        "mint": RGBColor(hex: "#00C7BE")!,
        "red": RGBColor(red: 0.95, green: 0.38, blue: 0.33),
    ]

    private static func adaptiveFamilyColor(for colorName: String) -> Color {
        let lightHex = CategoryColorFamily.hex(for: colorName, prefersLightBackground: true) ?? "#808080"
        let darkHex = CategoryColorFamily.hex(for: colorName, prefersLightBackground: false) ?? lightHex

        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? darkHex : lightHex
            return UIColor(Color(hexRGB: hex) ?? .gray)
        })
        #elseif canImport(AppKit)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? darkHex : lightHex
            return NSColor(Color(hexRGB: hex) ?? .gray)
        })
        #else
        return Color(hexRGB: lightHex) ?? .gray
        #endif
    }

    private static func defaultPresetColor(for colorName: String) -> Color? {
        switch colorName.lowercased() {
        case "blue":
            .blue
        case "deepblue":
            Color(red: 0.08, green: 0.24, blue: 0.68)
        case "green":
            .green
        case "lightgreen":
            Color(red: 0.58, green: 0.86, blue: 0.46)
        case "lightpink":
            Color(red: 1.0, green: 0.67, blue: 0.78)
        case "orange":
            .orange
        case "pink":
            .pink
        case "purple":
            .purple
        case "teal":
            .teal
        case "yellow":
            .yellow
        default:
            nil
        }
    }
}
