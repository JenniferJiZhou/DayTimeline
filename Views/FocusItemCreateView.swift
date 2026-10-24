import SwiftData
import SwiftUI

struct FocusItemCreateView: View {
    let store: CalendarStore
    var editingItem: PersistedFocusItem?
    var defaultCategory: LifeCategory?
    var onCancel: () -> Void
    var onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PersistedFocusItem.sortOrder)
    private var focusItems: [PersistedFocusItem]

    @FocusState private var isTitleFocused: Bool
    @State private var title: String
    @State private var lastAutoFilledLinkedTitle: String?
    @State private var linkedItemSelection: LinkedTimeBlockItemSelection?
    @State private var selectedCategory: LifeCategory?
    @State private var mode: FocusTimerMode = .stopwatch
    @State private var selectedPresetMinutes: Int? = 25
    @State private var customMinutes = "25"

    init(
        store: CalendarStore,
        defaultCategory: LifeCategory?,
        editingItem: PersistedFocusItem? = nil,
        initialTitle: String = "",
        initialLinkedItemSelection: LinkedTimeBlockItemSelection? = nil,
        shouldFocusTitleOnAppear: Bool = true,
        onCancel: @escaping () -> Void,
        onSave: @escaping () -> Void
    ) {
        self.store = store
        self.editingItem = editingItem
        self.defaultCategory = defaultCategory
        self.shouldFocusTitleOnAppear = shouldFocusTitleOnAppear
        self.onCancel = onCancel
        self.onSave = onSave
        let initialSelection = editingItem?.linkedItemSelection ?? initialLinkedItemSelection
        _title = State(initialValue: editingItem?.title ?? initialTitle)
        _lastAutoFilledLinkedTitle = State(initialValue: initialSelection?.title)
        _linkedItemSelection = State(initialValue: initialSelection)
        _selectedCategory = State(
            initialValue: editingItem?.lifeCategorySnapshot
                ?? initialSelection?.suggestedLifeCategory(in: store.categories)
                ?? defaultCategory
                ?? store.categories.first
        )
        _mode = State(initialValue: editingItem?.focusMode ?? .stopwatch)
        if let countdownDurationSeconds = editingItem?.countdownDurationSeconds,
           countdownDurationSeconds > 0 {
            let minutes = max(1, Int((countdownDurationSeconds / 60).rounded()))
            _selectedPresetMinutes = State(initialValue: [25, 45, 60].contains(minutes) ? minutes : nil)
            _customMinutes = State(initialValue: "\(minutes)")
        }
    }

    private let shouldFocusTitleOnAppear: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TextField("What are you focusing on?", text: Binding(
                    get: { CategoryNameFormatting.title(title, categoryName: selectedCategory?.name) },
                    set: { title = $0 }
                ))
                    .textFieldStyle(.roundedBorder)
                    .focused($isTitleFocused)

                LinkTaskProjectPickerControl(
                    store: store,
                    selection: $linkedItemSelection,
                    onSelect: applyLinkedItemSelection
                )

                LifeCategoryPickerControl(
                    selectedCategory: $selectedCategory,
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
        .navigationTitle(editingItem == nil ? "Create Focus Item" : "Edit Focus Item")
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
        .onAppear {
            if shouldFocusTitleOnAppear {
                isTitleFocused = true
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

    private var resolvedDefaultCategory: LifeCategory {
        selectedCategory ?? defaultCategory ?? LifeCategory(
            id: UUID(),
            name: "Other",
            symbolName: "circle.grid.2x2.fill",
            colorName: "gray",
            sortOrder: 0
        )
    }

    private var categoryOptions: [LifeCategory] {
        let sortedCategories = store.categories.sorted { $0.sortOrder < $1.sortOrder }
        guard let selectedCategory,
              !sortedCategories.contains(where: { $0.id == selectedCategory.id })
        else {
            return sortedCategories
        }

        return [selectedCategory] + sortedCategories
    }

    private func save() {
        guard canSave else {
            return
        }

        let now = Date()
        let category = resolvedDefaultCategory
        if let editingItem {
            editingItem.title = trimmedTitle
            editingItem.categoryName = category.name
            editingItem.categorySymbolName = category.symbolName
            editingItem.categoryColorName = category.colorName
            editingItem.timerModeRawValue = mode.rawValue
            editingItem.countdownDurationSeconds = mode == .countdown ? countdownDurationSeconds : nil
            editingItem.linkedTaskKindRaw = linkedItemSelection?.kind.rawValue
            editingItem.linkedTaskId = linkedItemSelection?.id
            editingItem.linkedTaskTitleSnapshot = linkedItemSelection?.title
            editingItem.linkedTaskCategoryNameSnapshot = linkedItemSelection?.categoryName
            editingItem.linkedTaskDateSnapshot = linkedItemSelection?.date
            editingItem.linkedDeadlineOccurrenceDueDate = linkedItemSelection?.deadlineOccurrenceDueDate
            editingItem.updatedAt = now
        } else {
            modelContext.insert(
                PersistedFocusItem(
                    title: trimmedTitle,
                    categoryName: category.name,
                    categorySymbolName: category.symbolName,
                    categoryColorName: category.colorName,
                    sourceKindRawValue: FocusItemSourceKind.manual.rawValue,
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
        }
        saveModelChanges()
        onSave()
        dismiss()
    }

    private func nextSortOrder() -> Double {
        (focusItems.map(\.sortOrder).max() ?? -1) + 1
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
}
