import SwiftUI

private struct CalendarHeaderSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var systemColorScheme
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
                .background(rgb.color)
                .environment(\.colorScheme, choice.calendarColorScheme ?? systemColorScheme)
                .foregroundStyle(foregroundColor)
        }
    }
}

extension View {
    func calendarHeaderSurface() -> some View {
        modifier(CalendarHeaderSurfaceModifier())
    }
}
