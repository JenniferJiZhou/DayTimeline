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
            content.foregroundStyle(foregroundColor)
        case let .solid(rgb):
            content
                .background(rgb.color.opacity(headerOpacity))
                .environment(\.colorScheme, choice.calendarColorScheme ?? systemColorScheme)
                .foregroundStyle(foregroundColor)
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
