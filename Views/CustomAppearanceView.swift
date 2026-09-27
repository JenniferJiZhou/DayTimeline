import SwiftData
import SwiftUI

struct CustomAppearanceView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var systemColorScheme
    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var categories: [PersistedLifeCategory]
    @AppStorage(CustomAppearancePreferences.categoryThemeKey)
    private var categoryThemeRawValue = CategoryTheme.default.rawValue
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue
    @AppStorage(CustomAppearancePreferences.temporalBackgroundChoiceKey)
    private var temporalBackgroundChoiceRawValue = TimelineTemporalBackgroundChoice.off.rawValue
    @AppStorage(CustomAppearancePreferences.sessionSurfaceStyleKey)
    private var sessionSurfaceStyleRawValue = SessionSurfaceStyle.clean.rawValue
    @State private var saveErrorMessage: String?

    var body: some View {
        Form {
            Section {
                ForEach(CategoryTheme.allCases) { theme in
                    Button {
                        selectTheme(theme)
                    } label: {
                        themeRow(theme)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Category theme, \(theme.displayName)")
                    .accessibilityAddTraits(
                        selectedTheme == theme ? .isSelected : []
                    )
                }
            } header: {
                Text("Category Theme")
            } footer: {
                Text("Themes recolor preset categories and their sessions. Custom colors stay unchanged.")
            }

            Section {
                ForEach(AppBackgroundChoice.allCases) { choice in
                    Button {
                        backgroundChoiceRawValue = choice.rawValue
                    } label: {
                        backgroundRow(choice)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Calendar background, \(choice.displayName)")
                    .accessibilityAddTraits(
                        selectedBackground == choice ? .isSelected : []
                    )
                }
            } header: {
                Text("Calendar Background")
            } footer: {
                Text("The selected solid color is used only behind Calendar views.")
            }

            Section {
                ForEach(TimelineTemporalBackgroundChoice.allCases) { choice in
                    Button {
                        temporalBackgroundChoiceRawValue = choice.rawValue
                        let currentBackground = AppBackgroundChoice.resolved(
                            rawValue: backgroundChoiceRawValue
                        )
                        backgroundChoiceRawValue = CalendarBackgroundPolicy
                            .backgroundAfterSelectingTemporal(
                                choice,
                                currentBackground: currentBackground
                            )
                            .rawValue
                    } label: {
                        temporalBackgroundRow(choice)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Past and future background, \(choice.displayName)")
                    .accessibilityAddTraits(
                        selectedTemporalBackground == choice ? .isSelected : []
                    )
                }
            } header: {
                Text("Past & Future Background")
            } footer: {
                Text("The first color marks elapsed time. The second color marks future time.")
            }

            Section {
                ForEach(SessionSurfaceStyle.allCases) { style in
                    Button {
                        sessionSurfaceStyleRawValue = style.rawValue
                    } label: {
                        sessionStyleRow(style)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Session style, \(style.displayName)")
                    .accessibilityAddTraits(
                        selectedSessionStyle == style ? .isSelected : []
                    )
                }
            } header: {
                Text("Session Style")
            } footer: {
                Text("Clean stays flat. Ember adds a static glow and subtle texture to Calendar sessions.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Custom Appearance")
        .alert("Unable to Change Theme", isPresented: Binding(
            get: { saveErrorMessage != nil },
            set: { if !$0 { saveErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveErrorMessage ?? "Please try again.")
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    dismiss()
                }
            }
        }
    }

    private var selectedTheme: CategoryTheme {
        CategoryTheme.resolved(rawValue: categoryThemeRawValue)
    }

    private var selectedBackground: AppBackgroundChoice {
        AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue)
    }

    private var selectedSessionStyle: SessionSurfaceStyle {
        SessionSurfaceStyle.resolved(rawValue: sessionSurfaceStyleRawValue)
    }

    private var selectedTemporalBackground: TimelineTemporalBackgroundChoice {
        TimelineTemporalBackgroundChoice.resolved(rawValue: temporalBackgroundChoiceRawValue)
    }

    private func themeRow(_ theme: CategoryTheme) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 9) {
                Text(theme.displayName)
                    .foregroundStyle(.primary)

                HStack(spacing: 5) {
                    if theme == .gradientFamilies {
                        ForEach(theme.swatches(prefersLightBackground: prefersLightBackground)) { swatch in
                            Circle()
                                .fill(swatch.color)
                                .frame(width: 17, height: 17)
                        }
                    } else {
                        ForEach(CategoryTheme.presetRoles, id: \.self) { role in
                            Circle()
                                .fill(CategoryColor.color(for: role, theme: theme))
                                .frame(width: 17, height: 17)
                        }
                    }
                }
            }

            Spacer(minLength: 12)

            Image(systemName: selectedTheme == theme ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selectedTheme == theme ? Color.accentColor : Color.secondary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 5)
    }

    private var prefersLightBackground: Bool {
        (selectedBackground.calendarColorScheme ?? systemColorScheme) == .light
    }

    private func selectTheme(_ theme: CategoryTheme) {
        guard theme == .gradientFamilies else {
            categoryThemeRawValue = theme.rawValue
            return
        }

        let topLevelCategories = categories
            .filter { !$0.isArchived && $0.parentId == nil }
            .sorted(by: categorySort)

        for (index, category) in topLevelCategories.enumerated() {
            let family = CategoryColorFamily.assigned(toTopLevelIndex: index)
            category.colorName = family.rawValue
            category.updatedAt = .now

            let children = categories
                .filter { !$0.isArchived && $0.parentId == category.id }
                .sorted(by: categorySort)
            for (childIndex, child) in children.enumerated() {
                child.colorName = family.subcategoryColorNames[
                    childIndex % family.subcategoryColorNames.count
                ]
                child.updatedAt = .now
            }
        }

        do {
            try modelContext.save()
            categoryThemeRawValue = theme.rawValue
        } catch {
            modelContext.rollback()
            saveErrorMessage = "The existing categories could not be matched to the new color families."
        }
    }

    private func categorySort(_ lhs: PersistedLifeCategory, _ rhs: PersistedLifeCategory) -> Bool {
        if lhs.sortOrder == rhs.sortOrder {
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        return lhs.sortOrder < rhs.sortOrder
    }

    private func backgroundRow(_ choice: AppBackgroundChoice) -> some View {
        HStack(spacing: 14) {
            Group {
                if let color = choice.tintColor {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(color)
                } else {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(.background)
                        .overlay {
                            Image(systemName: "circle.lefthalf.filled")
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(width: 38, height: 30)
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.primary.opacity(0.16), lineWidth: 1)
            }
            .overlay {
                if let foregroundColor = choice.resolvedForegroundColor {
                    Text("Aa")
                        .font(AppTypography.text(.caption, weight: .semibold))
                        .foregroundStyle(foregroundColor)
                }
            }

            Text(choice.displayName)
                .foregroundStyle(.primary)

            Spacer()

            Image(systemName: selectedBackground == choice ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selectedBackground == choice ? Color.accentColor : Color.secondary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }

    private func temporalBackgroundRow(_ choice: TimelineTemporalBackgroundChoice) -> some View {
        HStack(spacing: 14) {
            Group {
                if let past = choice.pastBackground?.tintColor,
                   let future = choice.futureBackground?.tintColor {
                    HStack(spacing: 0) {
                        Rectangle().fill(past)
                        Rectangle().fill(future)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(.background)
                        .overlay {
                            Image(systemName: "circle.slash")
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(width: 52, height: 30)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.primary.opacity(0.16), lineWidth: 1)
            }

            Text(choice.displayName)
                .foregroundStyle(.primary)

            Spacer(minLength: 12)

            Image(systemName: selectedTemporalBackground == choice ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selectedTemporalBackground == choice ? Color.accentColor : Color.secondary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 5)
    }

    private func sessionStyleRow(_ style: SessionSurfaceStyle) -> some View {
        HStack(spacing: 14) {
            sessionStylePreview(style)

            VStack(alignment: .leading, spacing: 3) {
                Text(style.displayName)
                    .foregroundStyle(.primary)

                Text(style.detailText)
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 10)

            Image(systemName: selectedSessionStyle == style ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selectedSessionStyle == style ? Color.accentColor : Color.secondary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }

    private func sessionStylePreview(_ style: SessionSurfaceStyle) -> some View {
        HStack(spacing: 4) {
            SessionBlockSurface(
                categoryColor: Color(hexRGB: "#E9653F") ?? .orange,
                categoryRGB: RGBColor(hex: "#E9653F"),
                state: .actual,
                style: style,
                background: selectedBackground,
                stableIdentifier: "settings-actual",
                height: 28,
                cornerRadius: 6
            )

            SessionBlockSurface(
                categoryColor: Color(hexRGB: "#2B7378") ?? .teal,
                categoryRGB: RGBColor(hex: "#2B7378"),
                state: .planned,
                style: style,
                background: selectedBackground,
                stableIdentifier: "settings-planned",
                height: 28,
                cornerRadius: 6
            )
            .overlay {
                ScheduledSessionOutlineShape(leadingInset: 0, cornerRadius: 6)
                    .stroke(
                        Color(hexRGB: "#2B7378")?.opacity(style == .ember ? 0.58 : 0.9) ?? .teal,
                        style: StrokeStyle(lineWidth: 1, dash: [5, 3])
                    )
            }
        }
        .frame(width: 82, height: 28)
    }
}

private struct CalendarCanvasBackgroundModifier: ViewModifier {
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

        if let color = choice.tintColor,
           let colorScheme = choice.calendarColorScheme {
            content
                .background(color.ignoresSafeArea())
                .environment(\.colorScheme, colorScheme)
                .foregroundStyle(foregroundColor)
        } else {
            content
                .foregroundStyle(foregroundColor)
        }
    }
}

extension View {
    func calendarCanvasBackground() -> some View {
        modifier(CalendarCanvasBackgroundModifier())
    }
}
