import SwiftUI

struct EditScheduledEventView: View {
    let store: CalendarStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: EditField?

    private let eventID: UUID
    private let occurrenceContext: ScheduledOccurrenceContext?
    private let createsDuplicate: Bool
    private let isOpenedFromRepeatingOccurrence: Bool

    @State private var title: String
    @State private var lastAutoFilledLinkedTitle: String?
    @State private var linkedItemSelection: LinkedTimeBlockItemSelection?
    @State private var selectedCategory: LifeCategory?
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var isAllDay: Bool
    @State private var repeatRule: EventRepeatRule
    @State private var repeatEndDate: Date?
    @State private var excludedOccurrenceStartTimes: [Date]
    @State private var customRepeatInterval: Int
    @State private var customRepeatUnit: CustomRepeatUnit
    @State private var customRepeatWeekdayValues: Set<Int>
    @State private var customRepeatMonthDayValues: Set<Int>
    @State private var locationName: String
    @State private var note: String
    @State private var isShowingDeleteConfirmation = false
    @State private var isShowingSaveScopeConfirmation = false

    init(
        store: CalendarStore,
        event: ScheduledEvent,
        occurrenceContext: ScheduledOccurrenceContext? = nil,
        createsDuplicate: Bool = false
    ) {
        self.store = store
        self.createsDuplicate = createsDuplicate
        eventID = createsDuplicate ? UUID() : event.id
        self.occurrenceContext = occurrenceContext
        isOpenedFromRepeatingOccurrence =
            !createsDuplicate && event.repeatRule.isRepeating && occurrenceContext != nil
        let linkedTitleSnapshot = event.linkedTaskTitleSnapshot
        let initialAutoFilledLinkedTitle = Self.initialAutoFilledLinkedTitle(
            title: event.title,
            linkedTitle: linkedTitleSnapshot
        )
        _title = State(initialValue: event.title)
        _lastAutoFilledLinkedTitle = State(initialValue: initialAutoFilledLinkedTitle)
        _linkedItemSelection = State(
            initialValue: LinkedTimeBlockItemSelection(
                kindRawValue: event.linkedTaskKindRaw,
                id: event.linkedTaskId,
                titleSnapshot: linkedTitleSnapshot,
                categoryNameSnapshot: event.linkedTaskCategoryNameSnapshot,
                dateSnapshot: event.linkedTaskDateSnapshot,
                deadlineOccurrenceDueDate: event.linkedDeadlineOccurrenceDueDate
            )
        )
        _selectedCategory = State(initialValue: event.category)
        _startTime = State(initialValue: occurrenceContext?.startTime ?? event.startTime)
        _endTime = State(initialValue: occurrenceContext?.endTime ?? event.endTime)
        _isAllDay = State(initialValue: event.isAllDay)
        _repeatRule = State(initialValue: createsDuplicate ? .none : event.repeatRule)
        _repeatEndDate = State(initialValue: createsDuplicate ? nil : event.repeatEndDate)
        _excludedOccurrenceStartTimes = State(
            initialValue: createsDuplicate ? [] : event.excludedOccurrenceStartTimes
        )
        _customRepeatInterval = State(initialValue: event.normalizedCustomRepeatInterval)
        _customRepeatUnit = State(initialValue: event.customRepeatUnit)
        _customRepeatWeekdayValues = State(
            initialValue: Set(event.customWeekdayValues(calendar: .current))
        )
        _customRepeatMonthDayValues = State(
            initialValue: Set(event.customMonthDayValues(calendar: .current))
        )
        _locationName = State(initialValue: event.locationName ?? "")
        _note = State(initialValue: event.note ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                TextField("Title", text: Binding(
                    get: { CategoryNameFormatting.title(title, categoryName: selectedCategory?.name) },
                    set: { title = $0 }
                ))
                    .font(AppTypography.text(.title2, weight: .semibold))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .focused($focusedField, equals: .title)
                    .accessibilityLabel("Title")

                LinkTaskProjectPickerControl(
                    store: store,
                    selection: $linkedItemSelection,
                    onSelect: applyLinkedItemSelection
                )

                LifeCategoryPickerControl(
                    selectedCategory: $selectedCategory,
                    fallbackCategories: sortedCategories
                )

                timeRangeControls

                Toggle("All-day", isOn: $isAllDay)
                    .accessibilityLabel("All-day")

                if !createsDuplicate {
                    Picker("Repeat", selection: $repeatRule) {
                        ForEach(EventRepeatRule.selectableCases) { rule in
                            Text(rule.title)
                                .tag(rule)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .accessibilityLabel("Repeat")
                }

                if repeatRule == .custom {
                    ScheduledEventCustomRepeatSection(
                        interval: $customRepeatInterval,
                        unit: $customRepeatUnit,
                        weekdayValues: $customRepeatWeekdayValues,
                        monthDayValues: $customRepeatMonthDayValues,
                        startTime: startTime
                    )
                }

                if !isTimeRangeValid {
                    Text("End time must be later than start time.")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.red)
                }

                if !isCustomRepeatValid {
                    Text("Choose at least one weekday or month day for this custom repeat.")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.red)
                }

                TextField("Location", text: $locationName)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Location")

                TextField("Note", text: $note, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...6)
                    .accessibilityLabel("Note")
            }
            .padding()
        }
        .onAppear {
            focusedField = .title
        }
        .onChange(of: repeatRule) { _, newRule in
            if newRule == .custom {
                ensureCustomRepeatDefaults()
            }
        }
        .onChange(of: isAllDay) { _, newValue in
            if newValue {
                normalizeAllDayRange()
            } else if endTime <= startTime {
                endTime = Calendar.current.date(byAdding: .hour, value: 1, to: startTime) ?? startTime
            }
        }
        .calendarControlTint(inheritedOnly: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
            }

            if !createsDuplicate {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", role: .destructive) {
                        isShowingDeleteConfirmation = true
                    }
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
            if isOpenedFromRepeatingOccurrence, let occurrenceContext {
                Button("Delete This Occurrence", role: .destructive) {
                    store.deleteScheduledEventOccurrence(
                        id: eventID,
                        occurrenceStartTime: occurrenceContext.startTime
                    )
                    dismiss()
                }

                Button("Delete This and Future Occurrences", role: .destructive) {
                    store.deleteScheduledEventOccurrencesFrom(
                        id: eventID,
                        occurrenceStartTime: occurrenceContext.startTime
                    )
                    dismiss()
                }
            } else {
                Button("Delete Plan", role: .destructive) {
                    store.deleteScheduledEvent(id: eventID)
                    dismiss()
                }
            }

            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Save Changes to Repeating Event",
            isPresented: $isShowingSaveScopeConfirmation,
            titleVisibility: .visible
        ) {
            Button("Only This Occurrence") {
                saveOnlyThisOccurrence()
            }

            Button("This and Future Occurrences") {
                saveThisAndFutureOccurrences()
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

    @ViewBuilder
    private var timeRangeControls: some View {
        if isAllDay {
            compactDateRange(
                start: DatePicker(
                    "Start",
                    selection: allDayStartDateBinding,
                    displayedComponents: [.date]
                ),
                end: DatePicker(
                    "End",
                    selection: allDayEndDateBinding,
                    displayedComponents: [.date]
                )
            )
        } else {
            CompactDateTimeRangePicker(
                startTime: $startTime,
                endTime: $endTime
            )
        }
    }

    private func compactDateRange<Start: View, End: View>(
        start: Start,
        end: End
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                start
                    .labelsHidden()
                    .accessibilityLabel("Start")

                Text("-")
                    .foregroundStyle(.secondary)

                end
                    .labelsHidden()
                    .accessibilityLabel("End")
            }

            VStack(alignment: .leading, spacing: 8) {
                start
                end
            }
        }
    }

    private var sortedCategories: [LifeCategory] {
        store.categories.sorted { $0.sortOrder < $1.sortOrder }
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isTimeRangeValid: Bool {
        endTime > startTime
    }

    private var canSave: Bool {
        !trimmedTitle.isEmpty
            && isTimeRangeValid
            && selectedCategory != nil
            && isCustomRepeatValid
    }

    private var deleteDialogTitle: String {
        isOpenedFromRepeatingOccurrence
            ? "Delete Repeating Event"
            : "Delete this planned event?"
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

        if isAllDay {
            normalizeAllDayRange()
        }
        ensureCustomRepeatDefaults()

        if isOpenedFromRepeatingOccurrence {
            isShowingSaveScopeConfirmation = true
        } else {
            saveDirectly()
        }
    }

    private func saveDirectly() {
        guard let event = editedEvent(
            id: eventID,
            repeatEndDate: createsDuplicate ? nil : repeatEndDate,
            excludedOccurrenceStartTimes: createsDuplicate ? [] : excludedOccurrenceStartTimes
        ) else {
            return
        }

        if createsDuplicate {
            store.addScheduledEvent(event)
        } else {
            store.updateScheduledEvent(event)
        }
        dismiss()
    }

    private func saveOnlyThisOccurrence() {
        guard let occurrenceContext,
              let event = editedEvent(
                id: eventID,
                repeatEndDate: nil,
                excludedOccurrenceStartTimes: []
              )
        else {
            return
        }

        store.updateScheduledEventOccurrenceOnly(
            id: eventID,
            occurrenceStartTime: occurrenceContext.startTime,
            editedEvent: event
        )
        dismiss()
    }

    private func saveThisAndFutureOccurrences() {
        guard let occurrenceContext,
              let event = editedEvent(
                id: eventID,
                repeatEndDate: nil,
                excludedOccurrenceStartTimes: []
              )
        else {
            return
        }

        store.updateScheduledEventOccurrencesFrom(
            id: eventID,
            occurrenceStartTime: occurrenceContext.startTime,
            editedEvent: event
        )
        dismiss()
    }

    private func editedEvent(
        id: UUID,
        repeatEndDate: Date?,
        excludedOccurrenceStartTimes: [Date]
    ) -> ScheduledEvent? {
        guard let selectedCategory else {
            return nil
        }

        let event = ScheduledEvent(
            id: id,
            title: trimmedTitle,
            category: selectedCategory,
            startTime: startTime,
            endTime: endTime,
            isAllDay: isAllDay,
            note: optionalText(note),
            locationName: optionalText(locationName),
            repeatRule: createsDuplicate ? .none : repeatRule,
            repeatEndDate: repeatEndDate,
            excludedOccurrenceStartTimes: excludedOccurrenceStartTimes,
            customRepeatInterval: customRepeatInterval,
            customRepeatUnitRawValue: customRepeatUnit.rawValue,
            customRepeatWeekdayValues: customRepeatWeekdayValues.sorted(),
            customRepeatMonthDayValues: customRepeatMonthDayValues.sorted(),
            linkedTaskKindRaw: linkedItemSelection?.kind.rawValue,
            linkedTaskId: linkedItemSelection?.id,
            linkedTaskTitleSnapshot: linkedItemSelection?.title,
            linkedTaskCategoryNameSnapshot: linkedItemSelection?.categoryName,
            linkedTaskDateSnapshot: linkedItemSelection?.date,
            linkedDeadlineOccurrenceDueDate: linkedItemSelection?.deadlineOccurrenceDueDate,
            archivedAt: createsDuplicate ? nil : store.scheduledEvent(id: eventID)?.archivedAt,
            archivedOccurrenceStartTimes: createsDuplicate ? nil : store.scheduledEvent(id: eventID)?.archivedOccurrenceStartTimes
        )

        return event
    }

    private func applyLinkedItemSelection(_ selection: LinkedTimeBlockItemSelection) {
        applyLinkedTitleIfNeeded(selection.title)

        if let suggestedCategory = suggestedCategory(for: selection) {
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

    private static func initialAutoFilledLinkedTitle(
        title: String,
        linkedTitle: String?
    ) -> String? {
        guard let linkedTitle,
              title.trimmingCharacters(in: .whitespacesAndNewlines)
                == linkedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        else {
            return nil
        }

        return linkedTitle
    }

    private func suggestedCategory(for selection: LinkedTimeBlockItemSelection) -> LifeCategory? {
        selection.suggestedLifeCategory(in: sortedCategories)
    }

    private func optionalText(_ value: String) -> String? {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedValue.isEmpty ? nil : trimmedValue
    }

    private func ensureCustomRepeatDefaults() {
        customRepeatInterval = max(customRepeatInterval, 1)

        if customRepeatWeekdayValues.isEmpty {
            customRepeatWeekdayValues.insert(Calendar.current.component(.weekday, from: startTime))
        }

        if customRepeatMonthDayValues.isEmpty {
            customRepeatMonthDayValues.insert(min(Calendar.current.component(.day, from: startTime), 30))
        }
    }

    private var allDayStartDateBinding: Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: startTime)
        } set: { newDate in
            updateAllDayStartDate(newDate)
        }
    }

    private var allDayEndDateBinding: Binding<Date> {
        Binding {
            inclusiveAllDayEndDate
        } set: { newDate in
            updateAllDayEndDate(newDate)
        }
    }

    private var inclusiveAllDayEndDate: Date {
        let calendar = Calendar.current
        let exclusiveEndDay = calendar.startOfDay(for: endTime)
        let fallbackStart = calendar.startOfDay(for: startTime)
        return calendar.date(byAdding: .day, value: -1, to: exclusiveEndDay) ?? fallbackStart
    }

    private func updateAllDayStartDate(_ newDate: Date) {
        let calendar = Calendar.current
        let newStart = calendar.startOfDay(for: newDate)
        let currentInclusiveEnd = inclusiveAllDayEndDate
        let clampedInclusiveEnd = max(calendar.startOfDay(for: currentInclusiveEnd), newStart)

        startTime = newStart
        endTime = calendar.date(byAdding: .day, value: 1, to: clampedInclusiveEnd) ?? newStart
    }

    private func updateAllDayEndDate(_ newDate: Date) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: startTime)
        let clampedInclusiveEnd = max(calendar.startOfDay(for: newDate), start)

        startTime = start
        endTime = calendar.date(byAdding: .day, value: 1, to: clampedInclusiveEnd) ?? start
    }

    private func normalizeAllDayRange() {
        updateAllDayEndDate(inclusiveAllDayEndDate)
    }
}

private enum EditField: Hashable {
    case title
}
