import SwiftUI

struct EditDeadlineView: View {
    let store: CalendarStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool

    private let deadlineID: UUID
    private let createdAt: Date
    private let completedOccurrenceDueDateValues: [Double]
    private let excludedOccurrenceDueDateValues: [Double]
    private let repeatEndDate: Date?
    private let occurrenceDueDate: Date?
    private let isOpenedFromRepeatingOccurrence: Bool
    private let initialIsReminderEnabled: Bool
    private let initialReminderOption: DeadlineReminderOption
    private let initialCustomReminderDate: Date
    private let initialReminderScope: DeadlineReminderScope
    private let initialReminderOccurrenceDate: Date?

    @State private var title: String
    @State private var dueDate: Date
    @State private var selectedCategory: DeadlineCategory?
    @State private var repeatRule: DeadlineRepeatRule
    @State private var customRepeatInterval: Int
    @State private var customRepeatUnit: CustomRepeatUnit
    @State private var customRepeatWeekdayValues: Set<Int>
    @State private var customRepeatMonthDayValues: Set<Int>
    @State private var isReminderEnabled: Bool
    @State private var reminderOption: DeadlineReminderOption
    @State private var customReminderDate: Date
    @State private var reminderScope: DeadlineReminderScope
    @State private var reminderOccurrenceDate: Date?
    @State private var note: String
    @State private var isCompleted: Bool
    @State private var isShowingDeleteConfirmation = false
    @State private var isShowingSaveScopeConfirmation = false
    @State private var isShowingRepeatingReminderScopeDialog = false

    init(
        store: CalendarStore,
        deadline: DeadlineItem,
        occurrenceDueDate: Date? = nil
    ) {
        self.store = store
        deadlineID = deadline.id
        createdAt = deadline.createdAt
        completedOccurrenceDueDateValues = deadline.completedOccurrenceDueDateValues
        excludedOccurrenceDueDateValues = deadline.excludedOccurrenceDueDateValues
        repeatEndDate = deadline.repeatEndDate
        self.occurrenceDueDate = occurrenceDueDate
        isOpenedFromRepeatingOccurrence = deadline.repeatRule.isRepeating && occurrenceDueDate != nil
        let visibleCompletion = deadline.repeatRule.isRepeating
            ? occurrenceDueDate.map { deadline.isOccurrenceCompleted(dueAt: $0) }
            : nil
        let existingReminderScope = deadline.reminderScope
        let isReminderEnabled = deadline.remindAt != nil && (!deadline.repeatRule.isRepeating || existingReminderScope != .none)
        let reminderReferenceDueDate = existingReminderScope == .series
            ? deadline.dueDate
            : (deadline.reminderOccurrenceDate ?? occurrenceDueDate ?? deadline.dueDate)
        let reminderOption = DeadlineReminderOption.inferred(
            remindAt: deadline.remindAt,
            dueDate: reminderReferenceDueDate
        )
        let customReminderDate = deadline.remindAt ?? Date().addingTimeInterval(60 * 60)
        let reminderOccurrenceDate = deadline.reminderOccurrenceDate
            ?? (existingReminderScope == .singleOccurrence ? occurrenceDueDate ?? deadline.dueDate : nil)
        initialIsReminderEnabled = isReminderEnabled
        initialReminderOption = reminderOption
        initialCustomReminderDate = customReminderDate
        initialReminderScope = existingReminderScope
        initialReminderOccurrenceDate = reminderOccurrenceDate
        _title = State(initialValue: deadline.title)
        _dueDate = State(initialValue: occurrenceDueDate ?? deadline.dueDate)
        _selectedCategory = State(initialValue: deadline.category)
        _repeatRule = State(initialValue: deadline.repeatRule)
        _customRepeatInterval = State(initialValue: deadline.normalizedCustomRepeatInterval)
        _customRepeatUnit = State(initialValue: deadline.customRepeatUnit)
        _customRepeatWeekdayValues = State(
            initialValue: Set(deadline.customWeekdayValues(calendar: .current))
        )
        _customRepeatMonthDayValues = State(
            initialValue: Set(deadline.customMonthDayValues(calendar: .current))
        )
        _isReminderEnabled = State(initialValue: isReminderEnabled)
        _reminderOption = State(initialValue: reminderOption)
        _customReminderDate = State(initialValue: customReminderDate)
        _reminderScope = State(initialValue: existingReminderScope)
        _reminderOccurrenceDate = State(initialValue: reminderOccurrenceDate)
        _note = State(initialValue: deadline.note)
        _isCompleted = State(initialValue: visibleCompletion ?? deadline.isCompleted)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                TextField("Title", text: $title)
                    .font(AppTypography.text(.title3, weight: .semibold))
                    .textFieldStyle(.roundedBorder)
                    .focused($isTitleFocused)
                    .accessibilityLabel("Title")

                DeadlineCategoryPickerControl(
                    selectedCategory: $selectedCategory,
                    fallbackCategories: sortedCategories
                )

                DatePicker(
                    "Due",
                    selection: $dueDate,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .accessibilityLabel("Due Date")

                Picker("Repeat", selection: $repeatRule) {
                    ForEach(DeadlineRepeatRule.selectableCases) { rule in
                        Text(rule.title)
                            .tag(rule)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityLabel("Repeat")

                if repeatRule == .custom {
                    ScheduledEventCustomRepeatSection(
                        interval: $customRepeatInterval,
                        unit: $customRepeatUnit,
                        weekdayValues: $customRepeatWeekdayValues,
                        monthDayValues: $customRepeatMonthDayValues,
                        startTime: dueDate
                    )
                }

                if !isCustomRepeatValid {
                    Text("Choose at least one weekday or month day for this custom repeat.")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.red)
                }

                DeadlineReminderControl(
                    isEnabled: $isReminderEnabled,
                    option: $reminderOption,
                    customDate: $customReminderDate,
                    dueDate: dueDate,
                    customReminderFootnote: customReminderFootnote
                )

                Toggle("Completed", isOn: $isCompleted)
                    .accessibilityLabel("Completed")

                TextField("Note", text: $note, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...6)
                    .accessibilityLabel("Note")
            }
            .padding()
        }
        .onAppear {
            isTitleFocused = true
        }
        .onChange(of: repeatRule) { _, newRule in
            if newRule == .custom {
                ensureCustomRepeatDefaults()
            }
            if newRule.isRepeating, isReminderEnabled, reminderScope == .none {
                showRepeatingReminderScopeDialog()
            }
            if !newRule.isRepeating {
                reminderScope = .none
                reminderOccurrenceDate = nil
            }
        }
        .onChange(of: isReminderEnabled) { _, newValue in
            if newValue, repeatRule.isRepeating, reminderScope == .none {
                showRepeatingReminderScopeDialog()
            }
            if !newValue {
                reminderScope = .none
                reminderOccurrenceDate = nil
            }
        }
        .onChange(of: reminderOption) { oldValue, newValue in
            guard oldValue != newValue,
                  isReminderEnabled,
                  repeatRule.isRepeating
            else {
                return
            }

            showRepeatingReminderScopeDialog()
        }
        .onChange(of: dueDate) { _, newValue in
            if reminderScope == .singleOccurrence {
                reminderOccurrenceDate = newValue
            }
        }
        .confirmationDialog(
            "This deadline repeats.",
            isPresented: $isShowingRepeatingReminderScopeDialog,
            titleVisibility: .visible
        ) {
            Button(singleOccurrenceScopeTitle) {
                applyRepeatingReminderScope(.singleOccurrence)
            }

            Button("This and future occurrences") {
                applyRepeatingReminderScope(.series)
            }

            Button("Cancel", role: .cancel) {
                cancelRepeatingReminderScopeChoice()
            }
        } message: {
            Text("Apply this reminder to:")
        }
        .calendarControlTint(inheritedOnly: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
            }

            ToolbarItem(placement: .destructiveAction) {
                Button("Delete", role: .destructive) {
                    isShowingDeleteConfirmation = true
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    save()
                }
                .disabled(!canSave)
            }
        }
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            if isOpenedFromRepeatingOccurrence, let occurrenceDueDate {
                Button("Delete This Deadline", role: .destructive) {
                    store.deleteDeadlineOccurrence(
                        id: deadlineID,
                        occurrenceDueDate: occurrenceDueDate
                    )
                    dismiss()
                }

                Button("Delete This and Future Deadlines", role: .destructive) {
                    store.deleteDeadlineOccurrencesFrom(
                        id: deadlineID,
                        occurrenceDueDate: occurrenceDueDate
                    )
                    dismiss()
                }
            } else {
                Button("Delete DDL", role: .destructive) {
                    store.deleteDeadline(id: deadlineID)
                    dismiss()
                }
            }

            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Save Changes to Repeating Deadline",
            isPresented: $isShowingSaveScopeConfirmation,
            titleVisibility: .visible
        ) {
            Button("Only This Deadline") {
                saveOnlyThisDeadline()
            }

            Button("This and Future Deadlines") {
                saveThisAndFutureDeadlines()
            }

            Button("Cancel", role: .cancel) {}
        }
    }

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(AppTypography.text(.headline))

            content()
        }
    }

    private func labeledField<Content: View>(
        _ label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(AppTypography.text(.caption))
                .foregroundStyle(.secondary)

            content()
        }
    }

    private var sortedCategories: [DeadlineCategory] {
        store.deadlineCategories.sorted { $0.sortOrder < $1.sortOrder }
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedTitle.isEmpty && selectedCategory != nil && isCustomRepeatValid
    }

    private var deleteDialogTitle: String {
        isOpenedFromRepeatingOccurrence
            ? "Delete Repeating Deadline"
            : "Delete this DDL?"
    }

    private var isCustomRepeatValid: Bool {
        guard repeatRule == .custom else {
            return true
        }

        guard customRepeatInterval >= 1 else {
            return false
        }

        switch customRepeatUnit {
        case .day, .year:
            return true
        case .week:
            return !customRepeatWeekdayValues.isEmpty
        case .month:
            return !customRepeatMonthDayValues.isEmpty
        }
    }

    private func save() {
        guard canSave else {
            return
        }

        ensureCustomRepeatDefaults()
        if isReminderEnabled, repeatRule.isRepeating, reminderScope == .none {
            showRepeatingReminderScopeDialog()
            return
        }

        if isOpenedFromRepeatingOccurrence {
            isShowingSaveScopeConfirmation = true
        } else {
            saveDirectly()
        }
    }

    private func saveDirectly() {
        guard let deadline = editedDeadline(
            id: deadlineID,
            createdAt: createdAt,
            completedOccurrenceDueDateValues: completedOccurrenceDueDateValues,
            excludedOccurrenceDueDateValues: excludedOccurrenceDueDateValues,
            repeatEndDate: repeatEndDate
        ) else {
            return
        }

        store.updateDeadline(deadline)
        dismiss()
    }

    private func saveOnlyThisDeadline() {
        guard let occurrenceDueDate,
              let deadline = editedDeadline(
                id: deadlineID,
                createdAt: .now,
                completedOccurrenceDueDateValues: [],
                excludedOccurrenceDueDateValues: [],
                repeatEndDate: nil
              )
        else {
            return
        }

        store.updateDeadlineOccurrenceOnly(
            id: deadlineID,
            occurrenceDueDate: occurrenceDueDate,
            editedDeadline: deadline
        )
        dismiss()
    }

    private func saveThisAndFutureDeadlines() {
        guard let occurrenceDueDate,
              let deadline = editedDeadline(
                id: deadlineID,
                createdAt: .now,
                completedOccurrenceDueDateValues: [],
                excludedOccurrenceDueDateValues: [],
                repeatEndDate: nil
              )
        else {
            return
        }

        store.updateDeadlineOccurrencesFrom(
            id: deadlineID,
            occurrenceDueDate: occurrenceDueDate,
            editedDeadline: deadline
        )
        dismiss()
    }

    private func editedDeadline(
        id: UUID,
        createdAt: Date,
        completedOccurrenceDueDateValues: [Double],
        excludedOccurrenceDueDateValues: [Double],
        repeatEndDate: Date?
    ) -> DeadlineItem? {
        guard let selectedCategory else {
            return nil
        }

        return DeadlineItem(
            id: id,
            title: trimmedTitle,
            dueDate: dueDate,
            category: selectedCategory,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            isCompleted: isCompleted,
            createdAt: createdAt,
            repeatRule: repeatRule,
            completedOccurrenceDueDateValues: completedOccurrenceDueDateValues,
            excludedOccurrenceDueDateValues: excludedOccurrenceDueDateValues,
            repeatEndDate: repeatEndDate,
            customRepeatInterval: customRepeatInterval,
            customRepeatUnitRawValue: customRepeatUnit.rawValue,
            customRepeatWeekdayValues: customRepeatWeekdayValues.sorted(),
            customRepeatMonthDayValues: customRepeatMonthDayValues.sorted(),
            remindAt: finalReminderDate,
            reminderScopeRaw: finalReminderScope.rawValue,
            reminderOccurrenceDate: finalReminderOccurrenceDate
        )
    }

    private var finalReminderDate: Date? {
        guard isReminderEnabled else {
            return nil
        }

        return reminderOption.reminderDate(dueDate: reminderReferenceDueDate, customDate: customReminderDate)
    }

    private var finalReminderScope: DeadlineReminderScope {
        guard isReminderEnabled, repeatRule.isRepeating else {
            return .none
        }

        return reminderScope
    }

    private var finalReminderOccurrenceDate: Date? {
        guard finalReminderScope == .singleOccurrence else {
            return nil
        }

        return reminderOccurrenceDate ?? reminderReferenceDueDate
    }

    private var reminderReferenceDueDate: Date {
        if repeatRule.isRepeating, reminderScope == .singleOccurrence {
            return reminderOccurrenceDate ?? occurrenceDueDate ?? dueDate
        }

        return dueDate
    }

    private var singleOccurrenceScopeTitle: String {
        isOpenedFromRepeatingOccurrence ? "This occurrence" : "First occurrence only"
    }

    private var customReminderFootnote: String? {
        guard isReminderEnabled,
              repeatRule.isRepeating,
              reminderScope == .series,
              reminderOption == .custom
        else {
            return nil
        }

        return "Custom reminders for repeating deadlines apply to the next reminder only."
    }

    private func showRepeatingReminderScopeDialog() {
        isShowingRepeatingReminderScopeDialog = true
    }

    private func applyRepeatingReminderScope(_ scope: DeadlineReminderScope) {
        reminderScope = scope
        reminderOccurrenceDate = scope == .singleOccurrence
            ? (occurrenceDueDate ?? dueDate)
            : nil
        isReminderEnabled = true
    }

    private func cancelRepeatingReminderScopeChoice() {
        isReminderEnabled = initialIsReminderEnabled
        reminderOption = initialReminderOption
        customReminderDate = initialCustomReminderDate
        reminderScope = initialReminderScope
        reminderOccurrenceDate = initialReminderOccurrenceDate
    }

    private func ensureCustomRepeatDefaults() {
        customRepeatInterval = max(customRepeatInterval, 1)

        if customRepeatWeekdayValues.isEmpty {
            customRepeatWeekdayValues.insert(Calendar.current.component(.weekday, from: dueDate))
        }

        if customRepeatMonthDayValues.isEmpty {
            customRepeatMonthDayValues.insert(min(Calendar.current.component(.day, from: dueDate), 30))
        }
    }
}

struct MissingDeadlineView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ContentUnavailableView(
            "DDL Not Found",
            systemImage: "checklist.unchecked",
            description: Text("This DDL may have already been deleted.")
        )
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    dismiss()
                }
            }
        }
    }
}
