import SwiftData
import SwiftUI

struct FocusItemConfigureFromCategoryView: View {
    let store: CalendarStore
    let category: LifeCategory
    var onCancel: () -> Void
    var onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PersistedFocusItem.sortOrder)
    private var focusItems: [PersistedFocusItem]
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var personalTaskItems: [PersistedPersonalTaskItem]

    @State private var title: String
    @State private var lastAutoFilledLinkedTitle: String?
    @State private var linkedItemSelection: LinkedTimeBlockItemSelection?
    @State private var selectedCategory: LifeCategory
    @State private var mode: FocusTimerMode = .stopwatch
    @State private var selectedPresetMinutes: Int? = 25
    @State private var customMinutes = "25"

    init(
        store: CalendarStore,
        category: LifeCategory,
        onCancel: @escaping () -> Void,
        onSave: @escaping () -> Void
    ) {
        self.store = store
        self.category = category
        self.onCancel = onCancel
        self.onSave = onSave
        _title = State(initialValue: category.name)
        _selectedCategory = State(initialValue: category)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: primarySymbolName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(primaryColor)
                        .frame(width: 36, height: 36)
                        .background(
                            Circle()
                                .fill(primaryColor.opacity(0.14))
                        )

                    TextField("What are you focusing on?", text: Binding(
                        get: { CategoryNameFormatting.title(title, categoryName: selectedCategory.name) },
                        set: { title = $0 }
                    ))
                        .textFieldStyle(.roundedBorder)
                }

                LinkTaskProjectPickerControl(
                    store: store,
                    selection: $linkedItemSelection,
                    onSelect: applyLinkedItemSelection
                )

                LifeCategoryPickerControl(
                    selectedCategory: selectedCategoryBinding,
                    fallbackCategories: categoryOptions
                )

                Picker("Mode", selection: $mode) {
                    ForEach(FocusTimerMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if mode == .countdown {
                    durationControls

                    if countdownDurationSeconds == nil {
                        Text("Enter a duration greater than 0 minutes.")
                            .font(AppTypography.text(.caption))
                            .foregroundStyle(.red)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("New Focus Item")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    onCancel()
                    dismiss()
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    save()
                }
                .disabled(!canSave)
            }
        }
    }

    private var durationControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text("Duration")
                        .font(AppTypography.text(.subheadline, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 12)
                    presetButtons
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Duration")
                        .font(AppTypography.text(.subheadline, weight: .semibold))
                        .foregroundStyle(.secondary)

                    presetButtons
                }
            }

            HStack(spacing: 12) {
                Text("Custom minutes")
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)

                Spacer(minLength: 12)

                TextField("25", text: $customMinutes)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 96)
                    .onChange(of: customMinutes) { _, _ in
                        selectedPresetMinutes = nil
                    }
            }
        }
    }

    private var presetButtons: some View {
        HStack(spacing: 8) {
            ForEach([25, 45, 60], id: \.self) { minutes in
                Button {
                    selectedPresetMinutes = minutes
                    customMinutes = "\(minutes)"
                } label: {
                    Text("\(minutes)m")
                        .font(AppTypography.text(.subheadline, weight: .semibold))
                        .frame(minWidth: 52)
                }
                .buttonStyle(.bordered)
                .tint(selectedPresetMinutes == minutes ? .accentColor : .secondary)
            }
        }
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedTitle.isEmpty && (mode == .stopwatch || countdownDurationSeconds != nil)
    }

    private var countdownDurationSeconds: TimeInterval? {
        guard let minutes = Int(customMinutes.trimmingCharacters(in: .whitespacesAndNewlines)),
              minutes > 0
        else {
            return nil
        }

        return TimeInterval(minutes * 60)
    }

    private func save() {
        guard canSave else {
            return
        }

        let now = Date()
        modelContext.insert(
            PersistedFocusItem(
                title: trimmedTitle,
                categoryName: selectedCategory.name,
                categorySymbolName: selectedCategory.symbolName,
                categoryColorName: selectedCategory.colorName,
                sourceKindRawValue: FocusItemSourceKind.lifeCategory.rawValue,
                timerModeRawValue: mode.rawValue,
                countdownDurationSeconds: mode == .countdown ? countdownDurationSeconds : nil,
                sortOrder: nextSortOrder(),
                createdAt: now,
                updatedAt: now,
                linkedTaskKindRaw: linkedItemSelection?.kind.rawValue,
                linkedTaskId: linkedItemSelection?.id,
                linkedTaskTitleSnapshot: linkedItemSelection?.title,
                linkedTaskCategoryNameSnapshot: linkedItemSelection?.categoryName,
                linkedTaskDateSnapshot: linkedItemSelection?.date,
                linkedDeadlineOccurrenceDueDate: linkedItemSelection?.deadlineOccurrenceDueDate
            )
        )
        saveModelChanges()
        onSave()
        dismiss()
    }

    private func nextSortOrder() -> Double {
        (focusItems.map(\.sortOrder).max() ?? -1) + 1
    }

    private var categoryOptions: [LifeCategory] {
        let sortedCategories = store.categories.sorted { $0.sortOrder < $1.sortOrder }
        if sortedCategories.contains(where: { $0.id == selectedCategory.id }) {
            return sortedCategories
        }

        return [selectedCategory] + sortedCategories
    }

    private var selectedCategoryBinding: Binding<LifeCategory?> {
        Binding {
            selectedCategory
        } set: { newValue in
            selectedCategory = newValue ?? category
        }
    }

    private func applyLinkedItemSelection(_ selection: LinkedTimeBlockItemSelection) {
        applyLinkedTitleIfNeeded(selection.title)

        if let suggestedCategory = selection.suggestedLifeCategory(in: categoryOptions) {
            selectedCategory = suggestedCategory
        }
    }

    private func applyLinkedTitleIfNeeded(_ linkedTitle: String) {
        let currentTitle = trimmedTitle

        guard currentTitle.isEmpty || currentTitle == lastAutoFilledLinkedTitle else {
            return
        }

        title = linkedTitle
        lastAutoFilledLinkedTitle = linkedTitle
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save focus item: \(error)")
        }
    }

    private func color(for colorName: String) -> Color {
        CategoryColor.color(for: colorName)
    }

    private var linkedDisplayMetadata: LinkedTaskDisplayMetadata? {
        guard let linkedItemSelection else {
            return nil
        }

        return LinkedTaskDisplayResolver.metadata(
            for: linkedItemSelection,
            personalTaskItems: personalTaskItems,
            lifeCategories: store.categories,
            fallbackCategory: selectedCategory
        )
    }

    private var primarySymbolName: String {
        (linkedDisplayMetadata?.isProject == true ? linkedDisplayMetadata?.projectPrimarySymbolName : nil)
            ?? selectedCategory.symbolName
    }

    private var primaryColor: Color {
        (linkedDisplayMetadata?.isProject == true ? linkedDisplayMetadata?.projectPrimaryTintColor : nil)
            ?? color(for: selectedCategory.colorName)
    }
}
