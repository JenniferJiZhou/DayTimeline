import SwiftUI

struct TimerSetupView: View {
    @ObservedObject var store: CalendarStore
    var defaultCategory: LifeCategory?
    var activeTimerMode: ActiveTimerMode = .regular
    var onStart: (FocusTimerMode, String, LifeCategory?, LinkedTimeBlockItemSelection?, TimeInterval?) -> Void
    var onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool

    @State private var mode: FocusTimerMode = .stopwatch
    @State private var title: String
    @State private var lastAutoFilledLinkedTitle: String?
    @State private var linkedItemSelection: LinkedTimeBlockItemSelection?
    @State private var selectedCategory: LifeCategory?
    @State private var selectedPresetMinutes: Int? = 25
    @State private var customMinutes = "25"

    init(
        store: CalendarStore,
        defaultCategory: LifeCategory?,
        activeTimerMode: ActiveTimerMode = .regular,
        onStart: @escaping (FocusTimerMode, String, LifeCategory?, LinkedTimeBlockItemSelection?, TimeInterval?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.store = store
        self.defaultCategory = defaultCategory
        self.activeTimerMode = activeTimerMode
        self.onStart = onStart
        self.onCancel = onCancel
        _title = State(initialValue: "")
        _selectedCategory = State(initialValue: defaultCategory ?? store.categories.first)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TextField("Title", text: $title)
                    .font(AppTypography.text(.title3, weight: .semibold))
                    .textFieldStyle(.roundedBorder)
                    .focused($isTitleFocused)

                if activeTimerMode == .focus {
                    LinkTaskProjectPickerControl(
                        store: store,
                        selection: $linkedItemSelection,
                        usesCompactRemoveButton: true,
                        onSelect: applyLinkedItemSelection
                    )
                }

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
        .navigationTitle(activeTimerMode == .focus ? "Start Focus Timer" : "Start Timer")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    onCancel()
                    dismiss()
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button("Start") {
                    onStart(
                        mode,
                        title,
                        selectedCategory,
                        linkedItemSelection,
                        mode == .countdown ? countdownDurationSeconds : nil
                    )
                    dismiss()
                }
                .disabled(!canStart)
            }
        }
        .onAppear {
            isTitleFocused = true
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

    private var canStart: Bool {
        switch mode {
        case .stopwatch:
            return true
        case .countdown:
            return countdownDurationSeconds != nil
        }
    }

    private var countdownDurationSeconds: TimeInterval? {
        guard let minutes = Int(customMinutes.trimmingCharacters(in: .whitespacesAndNewlines)),
              minutes > 0
        else {
            return nil
        }

        return TimeInterval(minutes * 60)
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

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func applyLinkedItemSelection(_ selection: LinkedTimeBlockItemSelection) {
        applyLinkedTitleIfNeeded(selection.title)

        if let suggestedCategory = selection.suggestedLifeCategory(in: categoryOptions) {
            selectedCategory = suggestedCategory
        }
    }

    private func applyLinkedTitleIfNeeded(_ linkedTitle: String) {
        guard trimmedTitle.isEmpty || trimmedTitle == lastAutoFilledLinkedTitle else {
            return
        }

        title = linkedTitle
        lastAutoFilledLinkedTitle = linkedTitle
    }
}
