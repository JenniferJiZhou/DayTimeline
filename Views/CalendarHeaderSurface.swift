import SwiftUI

private struct CalendarHeaderSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue
    @AppStorage(CustomAppearancePreferences.temporalBackgroundChoiceKey)
    private var temporalBackgroundChoiceRawValue = TimelineTemporalBackgroundChoice.off.rawValue

    @ViewBuilder
    func body(content: Content) -> some View {
        let selectedBackground = AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue)
        let temporalBackground = TimelineTemporalBackgroundChoice.resolved(
            rawValue: temporalBackgroundChoiceRawValue
        )
        let choice = CalendarBackgroundPolicy.effectiveBackground(
            selectedBackground: selectedBackground,
            temporalBackground: temporalBackground,
            systemColorScheme: systemColorScheme
        )
        let foregroundColor = CalendarBackgroundPolicy.foregroundRGB(
            for: choice,
            selectedBackground: selectedBackground,
            temporalBackground: temporalBackground
        )?.color ?? Color.primary
        switch choice.calendarHeaderSurfaceStyle {
        case .systemSecondary:
            content.foregroundStyle(foregroundColor).calendarControlTint(onCalendarSurface: true)
        case let .solid(rgb):
            content
                .background(rgb.color.opacity(headerOpacity))
                .environment(\.colorScheme, choice.calendarColorScheme ?? systemColorScheme)
                .foregroundStyle(foregroundColor)
                .calendarControlTint(onCalendarSurface: true)
        }
    }

    private var headerOpacity: Double {
        #if os(macOS)
        CalendarBackgroundPolicy.headerOpacity(reduceTransparency: reduceTransparency)
        #else
        1
        #endif
    }
}

private struct CalendarChromeHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct CalendarChromeUnderlayKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Only the canvas ignores the top safe area; the controls retain their native window position.
struct CalendarChromeOverlay<Header: View, Canvas: View>: View {
    var enabled = true
    @ViewBuilder var header: () -> Header
    @ViewBuilder var canvas: (CGFloat) -> Canvas
    @State private var headerHeight: CGFloat = 0

    var body: some View {
        #if os(macOS)
        if enabled {
            GeometryReader { geometry in
                ZStack(alignment: .top) {
                    canvas(headerHeight + geometry.safeAreaInsets.top)
                        .ignoresSafeArea(.container, edges: .top)
                    header()
                        .fixedSize(horizontal: false, vertical: true)
                        .background(GeometryReader { headerGeometry in
                            Color.clear.preference(key: CalendarChromeHeightKey.self, value: headerGeometry.size.height)
                        })
                }
            }
            .onPreferenceChange(CalendarChromeHeightKey.self) { headerHeight = $0 }
            .preference(key: CalendarChromeUnderlayKey.self, value: true)
        } else {
            VStack(spacing: 0) { header(); canvas(0) }
        }
        #else
        VStack(alignment: .leading, spacing: 0) { header(); canvas(0) }
        #endif
    }
}

extension View {
    func calendarControlTint(onCalendarSurface: Bool = false, isEnabled: Bool = true, inheritedOnly: Bool = false) -> some View {
        modifier(CalendarControlTintModifier(onCalendarSurface: onCalendarSurface, isEnabled: isEnabled, inheritedOnly: inheritedOnly))
    }

    func calendarProminentButtonStyle() -> some View {
        modifier(CalendarProminentButtonModifier())
    }

    @ViewBuilder
    func calendarHeaderVerticalPadding(_ originalPadding: CGFloat, macBottomPadding: CGFloat? = nil) -> some View {
        #if os(macOS)
        padding(.top, 2).padding(.bottom, macBottomPadding ?? originalPadding)
        #else
        padding(.vertical, originalPadding)
        #endif
    }

    @ViewBuilder
    func calendarScrollContentInset(_ topInset: CGFloat) -> some View {
        #if os(macOS)
        contentMargins(.top, topInset, for: .scrollContent)
        #else
        self
        #endif
    }

    func calendarHeaderSurface() -> some View {
        modifier(CalendarHeaderSurfaceModifier())
    }

    func calendarWindowToolbarSurface(isCalendarActive: Bool) -> some View {
        modifier(CalendarWindowToolbarSurfaceModifier(isCalendarActive: isCalendarActive))
    }
}

private struct CalendarControlPaletteKey: EnvironmentKey {
    static let defaultValue: CalendarControlPalette? = nil
}

extension EnvironmentValues {
    var calendarControlPalette: CalendarControlPalette? {
        get { self[CalendarControlPaletteKey.self] }
        set { self[CalendarControlPaletteKey.self] = newValue }
    }
}

private struct CalendarControlTintModifier: ViewModifier {
    let onCalendarSurface: Bool
    let isEnabled: Bool
    let inheritedOnly: Bool
    @Environment(\.calendarControlPalette) private var inheritedPalette
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var background = AppBackgroundChoice.system.rawValue
    @AppStorage(CustomAppearancePreferences.temporalBackgroundChoiceKey)
    private var temporal = TimelineTemporalBackgroundChoice.off.rawValue

    func body(content: Content) -> some View {
        let pair = isEnabled && (!inheritedOnly || inheritedPalette != nil)
            ? CalendarBackgroundPolicy.controlPalette(selectedBackground: .resolved(rawValue: background),
            temporalBackground: .resolved(rawValue: temporal), systemColorScheme: colorScheme)
            : nil
        let palette = onCalendarSurface ? pair : pair?.onSystemSurface(colorScheme)
        content
            .environment(\.calendarControlPalette, palette)
            .tint(palette?.accent.color)
    }
}

/// Explicit label/fill colors avoid white-on-pale native prominent buttons.
private struct CalendarProminentButtonModifier: ViewModifier {
    @Environment(\.calendarControlPalette) private var palette
    @ViewBuilder func body(content: Content) -> some View {
        if palette != nil { content.buttonStyle(CalendarProminentButtonStyle()) }
        else { content.buttonStyle(.borderedProminent) }
    }
}

private struct CalendarProminentButtonStyle: ButtonStyle {
    @Environment(\.calendarControlPalette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if let palette, configuration.role != .destructive {
            configuration.label
                .padding(.horizontal, controlSize == .small ? 9 : 12)
                .padding(.vertical, controlSize == .small ? 4 : 6)
                .foregroundStyle(palette.onAccent.color)
                .background(palette.accent.color, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(RoundedRectangle(cornerRadius: 7))
                .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
        } else {
            configuration.label.foregroundStyle(.red)
        }
    }
}

private struct CalendarWindowToolbarSurfaceModifier: ViewModifier {
    let isCalendarActive: Bool
    #if os(macOS)
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var hasCanvasUnderlay = false
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundRawValue = AppBackgroundChoice.system.rawValue
    @AppStorage(CustomAppearancePreferences.temporalBackgroundChoiceKey)
    private var temporalRawValue = TimelineTemporalBackgroundChoice.off.rawValue
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        let choice = CalendarBackgroundPolicy.windowToolbarBackground(
            isCalendarActive: isCalendarActive,
            selectedBackground: .resolved(rawValue: backgroundRawValue),
            temporalBackground: .resolved(rawValue: temporalRawValue),
            systemColorScheme: systemColorScheme
        )
        let opacity = CalendarBackgroundPolicy.headerOpacity(reduceTransparency: reduceTransparency)
        // The date header's ShapeStyle background already fills the top safe area.
        // A second native tint would compound its opacity instead of showing the grid.
        let style = hasCanvasUnderlay && choice != nil
            ? AnyShapeStyle(Color.clear)
            : choice?.rgb.map { AnyShapeStyle($0.color.opacity(opacity)) } ?? AnyShapeStyle(.bar)
        // Keep one modifier structure across tab switches so navigation state is retained.
        content
            .toolbarBackground(style, for: .windowToolbar)
            // A visible, clear style preserves toolbarColorScheme's native contrast.
            .toolbarBackground(choice == nil ? .automatic : .visible, for: .windowToolbar)
            .toolbarColorScheme(choice?.calendarColorScheme, for: .windowToolbar)
            .onPreferenceChange(CalendarChromeUnderlayKey.self) { hasCanvasUnderlay = $0 }
        #else
        content
        #endif
    }
}
