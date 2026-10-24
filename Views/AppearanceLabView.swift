import SwiftData
import SwiftUI

struct AppearanceLabView: View {
    let store: CalendarStore
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \PersistedLifeCategory.sortOrder) private var categories: [PersistedLifeCategory]
    @State private var draft: AppearanceLabDraft?
    @State private var saveError: String?
    @State private var showsImportConfirmation = false
    // Observe only production background preferences; never write them from the Lab.
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundRawValue = AppBackgroundChoice.system.rawValue
    @AppStorage(CustomAppearancePreferences.temporalBackgroundChoiceKey)
    private var temporalBackgroundRawValue = TimelineTemporalBackgroundChoice.off.rawValue

    var body: some View {
        Group {
            if let draft {
                AppearanceLabWorkspace(
                    store: store,
                    draft: Binding(get: { self.draft ?? draft }, set: { self.draft = $0 }),
                    palette: draft.palette.followingBackground(
                        background: backgroundRawValue, temporalBackground: temporalBackgroundRawValue
                    )
                )
            } else {
                ProgressView("Preparing your palette…")
            }
        }
        .navigationTitle("Appearance Lab")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close Lab") { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Import Current Appearance", systemImage: "arrow.down.doc") {
                    showsImportConfirmation = true
                }
                .labelStyle(.iconOnly)
            }
        }
        .confirmationDialog("Refresh the Lab's saved theme and category colors?", isPresented: $showsImportConfirmation) {
            Button("Import Current Appearance") {
                // Keep per-background texture studies while refreshing the value snapshot.
                draft = AppearanceLabDraft(palette: capturePalette(), textures: draft?.textures ?? [:],
                                           printTextures: draft?.printTextures ?? [:])
            }
        } message: {
            Text("Backgrounds already follow the app automatically. This refreshes the saved theme and category palette, keeping both texture studies. The regular app stays unchanged.")
        }
        .task {
            guard draft == nil else { return }
            draft = AppearanceLabStorage.load() ?? AppearanceLabDraft(palette: capturePalette())
        }
        .onChange(of: draft) { _, value in
            guard let value else { return }
            do { try AppearanceLabStorage.save(value) }
            catch { saveError = error.localizedDescription }
        }
        .alert("Lab draft could not be saved", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) { Button("OK") { saveError = nil } } message: { Text(saveError ?? "") }
        #if os(macOS)
        .frame(minWidth: 850, idealWidth: 1100, minHeight: 650, idealHeight: 820)
        #endif
    }

    private func capturePalette() -> AppearanceLabPalette {
        AppearanceLabPalette(
            categoryTheme: CustomAppearancePreferences.selectedCategoryTheme.rawValue,
            background: CustomAppearancePreferences.selectedBackgroundChoice.rawValue,
            temporalBackground: CustomAppearancePreferences.selectedTemporalBackgroundChoice.rawValue,
            sessionStyle: CustomAppearancePreferences.selectedSessionSurfaceStyle.rawValue,
            categories: categories.filter { !$0.isArchived }.map {
                AppearanceLabCategory(id: $0.id, name: $0.name, symbolName: $0.symbolName,
                                      colorName: $0.colorName, parentID: $0.parentId, isGroup: $0.isGroup)
            },
            capturedAt: .now
        )
    }
}

private struct AppearanceLabWorkspace: View {
    let store: CalendarStore
    @Binding var draft: AppearanceLabDraft
    let palette: AppearanceLabPalette
    @State private var selectedDate = Date()
    @State private var dayCount = 1
    @State private var textured = true
    @State private var style = AppearanceLabStyle.wetPigment
    @State private var showsStudio = false
    @State private var showsPalette = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Calendar · \(style.displayName)", systemImage: "flask")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Button("Palette", systemImage: "swatchpalette") { showsPalette = true }
                        .labelStyle(.iconOnly)
                    Button("Texture Studio", systemImage: "slider.horizontal.3") { showsStudio = true }
                        .labelStyle(.iconOnly)
                }
                Text("Backgrounds follow the app. Theme, category colors and texture studies stay in this read-only Lab.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Lab style", selection: $style) {
                    ForEach(AppearanceLabStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                HStack {
                    Button { stepDate(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Previous calendar period")
                    DatePicker("Date", selection: $selectedDate, displayedComponents: .date)
                        .labelsHidden()
                    Button { stepDate(1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Next calendar period")
                    Spacer(minLength: 0)
                    Button("Today") { selectedDate = .now }
                }
                HStack {
                    Picker("Calendar view", selection: $dayCount) {
                        Text("Day").tag(1)
                        Text("Week").tag(7)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 160)
                    Spacer(minLength: 8)
                    Picker("Background comparison", selection: $textured) {
                        Text("Original fill").tag(false)
                        Text("Textured").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
                }
            }
            .padding(16)
            Divider()
            AppearanceLabCalendar(store: store, palette: palette, textures: draft.textures,
                                  selectedDate: selectedDate, dayCount: dayCount, textured: textured,
                                  style: style, printTextures: draft.printTextures)
        }
        .sheet(isPresented: $showsStudio) {
            NavigationStack { AppearanceLabStudio(draft: $draft, palette: palette, style: style) }
        }
        .sheet(isPresented: $showsPalette) {
            NavigationStack { AppearanceLabPaletteView(palette: palette) }
        }
    }

    private func stepDate(_ direction: Int) {
        selectedDate = Calendar.current.date(byAdding: .day, value: direction * dayCount, to: selectedDate) ?? selectedDate
    }
}

private struct AppearanceLabStudio: View {
    @Binding var draft: AppearanceLabDraft
    let palette: AppearanceLabPalette
    let style: AppearanceLabStyle
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var surfaceIndex = 0

    private var surfaces: [AppBackgroundChoice] { palette.surfaces }
    private var surface: AppBackgroundChoice { surfaces[min(surfaceIndex, surfaces.count - 1)] }
    private var settings: Binding<WatercolorSettings> {
        let key = surface.rawValue
        return Binding(get: { draft.texture(for: key) }, set: { draft.textures[key] = $0 })
    }
    private var printSettings: Binding<VintagePrintSettings> {
        let key = surface.rawValue
        return Binding(get: { draft.printTexture(for: key) }, set: { draft.printTextures[key] = $0 })
    }

    var body: some View {
        Form {
            Section("Current colors") {
                Picker("Surface", selection: $surfaceIndex) {
                    ForEach(surfaces.indices, id: \.self) { index in
                        Text(surfaces[index].displayName).tag(index)
                    }
                }
                Group {
                    if style == .wetPigment {
                        WatercolorField(background: surface, settings: settings.wrappedValue, colorScheme: colorScheme)
                    } else {
                        VintagePrintField(background: surface, settings: printSettings.wrappedValue, colorScheme: colorScheme)
                    }
                }
                .frame(height: 170)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                Text("Backgrounds follow your current appearance. Each style and background keeps its own saved settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if style == .wetPigment {
                Section("Wet pigment") {
                    control("Intensity", value: settings.intensity, range: 0...2)
                    control("Bloom opacity", value: settings.bloomOpacity, range: 0...0.3)
                    control("Diffusion", value: settings.blurRadius, range: 20...140, suffix: " pt")
                    control("Bloom size", value: settings.bloomScale, range: 0.5...2.5, suffix: "×")
                    Button("Reset This Surface") { draft.textures[surface.rawValue] = WatercolorSettings() }
                }
            } else {
                Section("Vintage print") {
                    control("Intensity", value: printSettings.intensity, range: 0...2)
                    control("Uneven ink", value: printSettings.inkContrast, range: 0...1)
                    control("Paper & ink grain", value: printSettings.grain, range: 0...1)
                    control("Print scale", value: printSettings.scale, range: 0.5...2, suffix: "×")
                    Button("Reset This Surface") { draft.printTextures[surface.rawValue] = VintagePrintSettings() }
                    Text("Static matte ink, fine paper grain and dry brayer marks. No illustrations or animated noise.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: surfaces) { _, updated in
            // A live change from a two-color combination to a solid color removes the second tab.
            surfaceIndex = min(surfaceIndex, updated.count - 1)
        }
        .navigationTitle("\(style.displayName) Studio")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        #if os(macOS)
        .frame(width: 480, height: 660)
        #endif
    }

    private func control(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String = "") -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue.formatted(.number.precision(.fractionLength(suffix == " pt" ? 0 : 2))) + suffix)
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range) { Text(title) }
        }
    }
}

private struct AppearanceLabPaletteView: View {
    let palette: AppearanceLabPalette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        List {
            Section {
                LabeledContent("Theme", value: CategoryTheme.resolved(rawValue: palette.categoryTheme).displayName)
                LabeledContent("Background", value: AppBackgroundChoice.resolved(rawValue: palette.background).displayName)
                LabeledContent("Past / future", value: TimelineTemporalBackgroundChoice.resolved(rawValue: palette.temporalBackground).displayName)
                LabeledContent("Session style", value: SessionSurfaceStyle.resolved(rawValue: palette.sessionStyle).displayName)
                LabeledContent("Palette captured", value: palette.capturedAt.formatted(date: .abbreviated, time: .shortened))
            } header: {
                Text("Lab appearance")
            } footer: {
                Text("Backgrounds follow the app. Theme and category colors remain a snapshot until you import them.")
            }
            Section("Categories & subcategories") {
                if palette.categories.isEmpty { Text("No categories in this palette.").foregroundStyle(.secondary) }
                ForEach(palette.categories) { category in
                    HStack {
                        Image(systemName: category.symbolName).frame(width: 24)
                        VStack(alignment: .leading) {
                            Text(CategoryNameFormatting.displayName(category.name))
                            if let parent = palette.categories.first(where: { $0.id == category.parentID }) {
                                Text(parent.name).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        ForEach(palette.surfaces, id: \.rawValue) { surface in
                            Circle().fill(palette.categoryColor(category.colorName, on: surface, scheme: colorScheme))
                                .frame(width: 22, height: 22)
                                .accessibilityLabel("\(CategoryNameFormatting.displayName(category.name)) on \(surface.displayName)")
                        }
                    }
                }
            }
        }
        .navigationTitle("Lab Palette")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        #if os(macOS)
        .frame(width: 520, height: 640)
        #endif
    }
}

extension AppearanceLabPalette {
    var surfaces: [AppBackgroundChoice] {
        let background = AppBackgroundChoice.resolved(rawValue: background)
        let temporal = TimelineTemporalBackgroundChoice.resolved(rawValue: temporalBackground)
        if background == .system, let past = temporal.pastBackground, let future = temporal.futureBackground {
            return past == future ? [past] : [past, future]
        }
        return [background]
    }

    func categoryColor(_ name: String, on background: AppBackgroundChoice, scheme: ColorScheme) -> Color {
        CategoryColor.color(for: name, theme: .resolved(rawValue: categoryTheme), background: background,
                            systemColorScheme: scheme)
    }

    func foreground(on background: AppBackgroundChoice) -> Color {
        CalendarBackgroundPolicy.foregroundRGB(
            for: background, selectedBackground: .resolved(rawValue: self.background),
            temporalBackground: .resolved(rawValue: temporalBackground)
        )?.color ?? .primary
    }
}
