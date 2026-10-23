import SwiftUI

struct AddItemView: View {
    let store: CalendarStore
    @State private var itemType: AddItemType = .event

    var request: TimelineAddRequest
    var onFinish: () -> Void
    var onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Picker("Item Type", selection: $itemType) {
                ForEach(AddItemType.allCases) { type in
                    Text(type.rawValue).tag(type)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal)
            .padding(.vertical, 10)

            Divider()

            switch itemType {
            case .event:
                AddEventView(
                    store: store,
                    initialKind: request.kind,
                    initialStartTime: request.startTime,
                    initialEndTime: request.endTime,
                    onFinish: onFinish,
                    onCancel: onCancel
                )
            case .deadline:
                AddDeadlineView(
                    store: store,
                    initialDueDate: request.startTime,
                    onFinish: onFinish,
                    onCancel: onCancel
                )
            }
        }
        .calendarControlTint()
    }
}

private enum AddItemType: String, CaseIterable, Identifiable {
    case event = "Event"
    case deadline = "DDL"

    var id: Self {
        self
    }
}

private enum AddEventKind: String, CaseIterable, Identifiable {
    case scheduled = "Scheduled"
    case actual = "Actual"

    var id: Self {
        self
    }

    init(timelineKind: TimelineAddKind) {
        switch timelineKind {
        case .actual:
            self = .actual
        case .scheduled:
            self = .scheduled
        }
    }
}

private struct AddEventView: View {
    let store: CalendarStore
    @FocusState private var focusedField: AddEventField?

    @State private var eventKind: AddEventKind
    @State private var title = ""
    @State private var lastAutoFilledLinkedTitle: String?
    @State private var linkedItemSelection: LinkedTimeBlockItemSelection?
    @State private var selectedCategory: LifeCategory?
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var isAllDay = false
    @State private var repeatRule: EventRepeatRule = .none
    @State private var customRepeatInterval = 1
    @State private var customRepeatUnit: CustomRepeatUnit = .week
    @State private var customRepeatWeekdayValues: Set<Int>
    @State private var customRepeatMonthDayValues: Set<Int>
    @State private var locationName = ""
    @State private var projectProgressText = ""
    @State private var note = ""

    private let onFinish: () -> Void
    private let onCancel: () -> Void

    init(
        store: CalendarStore,
        initialKind: TimelineAddKind,
        initialStartTime: Date,
        initialEndTime: Date,
        onFinish: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.store = store
        self.onFinish = onFinish
        self.onCancel = onCancel
        _eventKind = State(initialValue: AddEventKind(timelineKind: initialKind))
        _selectedCategory = State(initialValue: store.categories.first)
        _startTime = State(initialValue: initialStartTime)
        _endTime = State(initialValue: initialEndTime)
        _customRepeatWeekdayValues = State(
            initialValue: [Calendar.current.component(.weekday, from: initialStartTime)]
        )
        _customRepeatMonthDayValues = State(
            initialValue: [min(Calendar.current.component(.day, from: initialStartTime), 30)]
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                titleTextField
                    .font(AppTypography.text(.title2, weight: .semibold))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .focused($focusedField, equals: .title)
                    .accessibilityLabel("Title")
                    .overlay(alignment: .leading) {
                        #if os(macOS)
                        if let placeholder = SessionCreationTitlePolicy.placeholder(
                            enteredTitle: title,
                            categoryName: selectedCategory?.name,
                            isTitleFocused: focusedField == .title
                        ) {
                            Text(placeholder)
                                .font(AppTypography.text(.title2, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        #endif
                    }

                LinkTaskProjectPickerControl(
                    store: store,
                    selection: $linkedItemSelection,
                    onSelect: applyLinkedItemSelection
                )

                categoryAndKindRow

                timeRangeControls

                if eventKind == .scheduled {
                    Toggle("All-day", isOn: $isAllDay)
                        .accessibilityLabel("All-day")

                    Picker("Repeat", selection: $repeatRule) {
                        ForEach(EventRepeatRule.selectableCases) { rule in
                            Text(rule.title)
                                .tag(rule)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .accessibilityLabel("Repeat")

                    if repeatRule == .custom {
                        ScheduledEventCustomRepeatSection(
                            interval: $customRepeatInterval,
                            unit: $customRepeatUnit,
                            weekdayValues: $customRepeatWeekdayValues,
                            monthDayValues: $customRepeatMonthDayValues,
                            startTime: startTime
                        )
                    }
                }

                if !isTimeRangeValid {
                    Text("End time must be later than start time.")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.red)
                }

                if eventKind == .scheduled, !isCustomRepeatValid {
                    Text("Choose at least one weekday or month day for this custom repeat.")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.red)
                }

                if eventKind == .actual {
                    projectProgressEditor

                    TextField("Note", text: $note, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(3...6)
                        .accessibilityLabel("Note")

                    TextField("Location", text: $locationName)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Location")
                } else {
                    TextField("Location", text: $locationName)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Location")

                    TextField("Note", text: $note, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(3...6)
                        .accessibilityLabel("Note")
                }
            }
            .padding()
        }
        .onAppear {
            #if !os(macOS)
            focusedField = .title
            #endif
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
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    onCancel()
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

    @ViewBuilder
    private var titleTextField: some View {
        #if os(macOS)
        // The overlay also handles whitespace-only input without inserting a title.
        TextField("Title", text: $title, prompt: Text(""))
        #else
        TextField("Title", text: $title)
        #endif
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

    private var categoryAndKindRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                categoryPicker

                Spacer(minLength: 12)

                eventKindPicker
                    .frame(minWidth: 190, maxWidth: 240)
            }

            VStack(alignment: .leading, spacing: 10) {
                categoryPicker

                eventKindPicker
                    .frame(maxWidth: 260)
            }
        }
    }

    private var categoryPicker: some View {
        #if os(macOS)
        LifeCategoryPickerControl(
            selectedCategory: $selectedCategory,
            fallbackCategories: sortedCategories,
            onDismiss: {
                focusedField = nil
            }
        )
        #else
        LifeCategoryPickerControl(
            selectedCategory: $selectedCategory,
            fallbackCategories: sortedCategories
        )
        #endif
    }

    private var eventKindPicker: some View {
        Picker("Scheduled or Actual", selection: $eventKind) {
            ForEach(AddEventKind.allCases) { kind in
                Text(kind.rawValue).tag(kind)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("Scheduled or Actual")
    }

    @ViewBuilder
    private var projectProgressEditor: some View {
        if shouldShowProjectProgressEditor {
            labeledField("Add Progress") {
                NoteEditorView(text: $projectProgressText, placeholder: "What moved forward?")
                    .frame(minHeight: 72)
                    .accessibilityLabel("Add Progress")
            }
        }
    }

    @ViewBuilder
    private var timeRangeControls: some View {
        if eventKind == .scheduled && isAllDay {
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

    private var resolvedTitle: String {
        #if os(macOS)
        SessionCreationTitlePolicy.resolvedTitle(
            enteredTitle: title,
            categoryName: selectedCategory?.name
        )
        #else
        trimmedTitle
        #endif
    }

    private var isTimeRangeValid: Bool {
        endTime > startTime
    }

    private var canSave: Bool {
        !resolvedTitle.isEmpty
            && isTimeRangeValid
            && selectedCategory != nil
            && (eventKind == .actual || isCustomRepeatValid)
    }

    private var shouldShowProjectProgressEditor: Bool {
        eventKind == .actual
            && linkedItemSelection?.kind == .project
            && linkedItemSelection?.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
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
        guard canSave, let selectedCategory else {
            return
        }

        switch eventKind {
        case .scheduled:
            saveScheduledEvent(category: selectedCategory)
        case .actual:
            saveActualSession(category: selectedCategory)
        }
    }

    private func saveScheduledEvent(category: LifeCategory) {
        if isAllDay {
            normalizeAllDayRange()
        }
        ensureCustomRepeatDefaults()

        store.addScheduledEvent(
            ScheduledEvent(
                id: UUID(),
                title: resolvedTitle,
                category: category,
                startTime: startTime,
                endTime: endTime,
                isAllDay: isAllDay,
                note: optionalText(note),
                locationName: optionalText(locationName),
                repeatRule: repeatRule,
                customRepeatInterval: customRepeatInterval,
                customRepeatUnitRawValue: customRepeatUnit.rawValue,
                customRepeatWeekdayValues: customRepeatWeekdayValues.sorted(),
                customRepeatMonthDayValues: customRepeatMonthDayValues.sorted(),
                linkedTaskKindRaw: linkedItemSelection?.kind.rawValue,
                linkedTaskId: linkedItemSelection?.id,
                linkedTaskTitleSnapshot: linkedItemSelection?.title,
                linkedTaskCategoryNameSnapshot: linkedItemSelection?.categoryName,
                linkedTaskDateSnapshot: linkedItemSelection?.date,
                linkedDeadlineOccurrenceDueDate: linkedItemSelection?.deadlineOccurrenceDueDate
            )
        )
        onFinish()
    }

    private func saveActualSession(category: LifeCategory) {
        let linkedItemSelection = linkedItemSelection
        store.addActualSession(
            ActualSession(
                id: UUID(),
                title: resolvedTitle,
                category: category,
                startTime: startTime,
                endTime: endTime,
                note: optionalText(note),
                locationName: optionalText(locationName),
                linkedScheduledEventId: nil,
                linkedTaskKindRaw: linkedItemSelection?.kind.rawValue,
                linkedTaskId: linkedItemSelection?.id,
                linkedTaskTitleSnapshot: linkedItemSelection?.title,
                linkedTaskCategoryNameSnapshot: linkedItemSelection?.categoryName,
                linkedTaskDateSnapshot: linkedItemSelection?.date,
                linkedDeadlineOccurrenceDueDate: linkedItemSelection?.deadlineOccurrenceDueDate
            )
        )
        store.addProjectProgressEntry(
            for: linkedItemSelection,
            text: projectProgressText,
            at: endTime
        )
        onFinish()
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

private enum AddEventField: Hashable {
    case title
}

struct CompactDateTimeRangePicker: View {
    @Binding var startTime: Date
    @Binding var endTime: Date

    @State private var isEditing = false

    private let calendar = Calendar.current

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isEditing.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "clock")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 22)

                    Text(summary)
                        .font(AppTypography.text(.subheadline, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: isEditing ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(.quaternary, lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Time")

            if isEditing {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        startPicker

                        Text("-")
                            .foregroundStyle(.secondary)

                        endPicker
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        startPicker
                        endPicker
                    }
                }
                .padding(.horizontal, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var startPicker: some View {
        DatePicker(
            "Start",
            selection: $startTime,
            displayedComponents: [.date, .hourAndMinute]
        )
        .accessibilityLabel("Start")
    }

    private var endPicker: some View {
        DatePicker(
            "End",
            selection: $endTime,
            displayedComponents: [.date, .hourAndMinute]
        )
        .accessibilityLabel("End")
    }

    private var summary: String {
        let includeYear = year(for: startTime) != year(for: Date())
            || year(for: endTime) != year(for: Date())

        if calendar.isDate(startTime, inSameDayAs: endTime) {
            return "\(dateText(startTime, includeYear: includeYear)), \(timeText(startTime)) - \(timeText(endTime))"
        }

        return "\(dateText(startTime, includeYear: includeYear)), \(timeText(startTime)) - \(dateText(endTime, includeYear: includeYear)), \(timeText(endTime))"
    }

    private func dateText(_ date: Date, includeYear: Bool) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let month = components.month ?? 1
        let day = components.day ?? 1

        guard includeYear else {
            return "\(month)/\(day)"
        }

        return "\(components.year ?? year(for: date))/\(month)/\(day)"
    }

    private func timeText(_ date: Date) -> String {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return String(
            format: "%02d:%02d",
            components.hour ?? 0,
            components.minute ?? 0
        )
    }

    private func year(for date: Date) -> Int {
        calendar.component(.year, from: date)
    }
}

private struct AddDeadlineView: View {
    let store: CalendarStore
    @FocusState private var isTitleFocused: Bool

    @State private var title = ""
    @State private var dueDate: Date
    @State private var selectedCategory: DeadlineCategory?
    @State private var repeatRule: DeadlineRepeatRule = .none
    @State private var customRepeatInterval = 1
    @State private var customRepeatUnit: CustomRepeatUnit = .week
    @State private var customRepeatWeekdayValues: Set<Int>
    @State private var customRepeatMonthDayValues: Set<Int>
    @State private var isReminderEnabled = false
    @State private var reminderOption: DeadlineReminderOption = .atDueTime
    @State private var customReminderDate = Date().addingTimeInterval(60 * 60)
    @State private var reminderScope: DeadlineReminderScope = .none
    @State private var reminderOccurrenceDate: Date?
    @State private var isShowingRepeatingReminderScopeDialog = false
    @State private var note = ""

    private let onFinish: () -> Void
    private let onCancel: () -> Void

    init(
        store: CalendarStore,
        initialDueDate: Date,
        onFinish: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.store = store
        self.onFinish = onFinish
        self.onCancel = onCancel
        _dueDate = State(initialValue: initialDueDate)
        _customRepeatWeekdayValues = State(
            initialValue: [Calendar.current.component(.weekday, from: initialDueDate)]
        )
        _customRepeatMonthDayValues = State(
            initialValue: [min(Calendar.current.component(.day, from: initialDueDate), 30)]
        )
        _selectedCategory = State(initialValue: nil)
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
            Button("First occurrence only") {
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
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    onCancel()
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
        guard canSave, let selectedCategory else {
            return
        }

        ensureCustomRepeatDefaults()
        if isReminderEnabled, repeatRule.isRepeating, reminderScope == .none {
            showRepeatingReminderScopeDialog()
            return
        }

        store.addDeadline(
            DeadlineItem(
                id: UUID(),
                title: trimmedTitle,
                dueDate: dueDate,
                category: selectedCategory,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                isCompleted: false,
                createdAt: .now,
                repeatRule: repeatRule,
                customRepeatInterval: customRepeatInterval,
                customRepeatUnitRawValue: customRepeatUnit.rawValue,
                customRepeatWeekdayValues: customRepeatWeekdayValues.sorted(),
                customRepeatMonthDayValues: customRepeatMonthDayValues.sorted(),
                remindAt: finalReminderDate,
                reminderScopeRaw: finalReminderScope.rawValue,
                reminderOccurrenceDate: finalReminderOccurrenceDate
            )
        )
        onFinish()
    }

    private var finalReminderDate: Date? {
        guard isReminderEnabled else {
            return nil
        }

        return reminderOption.reminderDate(dueDate: dueDate, customDate: customReminderDate)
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

        return reminderOccurrenceDate ?? dueDate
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
        reminderOccurrenceDate = scope == .singleOccurrence ? dueDate : nil
        isReminderEnabled = true
    }

    private func cancelRepeatingReminderScopeChoice() {
        isReminderEnabled = false
        reminderScope = .none
        reminderOccurrenceDate = nil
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

struct DeadlineReminderControl: View {
    @Binding var isEnabled: Bool
    @Binding var option: DeadlineReminderOption
    @Binding var customDate: Date

    let dueDate: Date
    var customReminderFootnote: String? = nil

    private var reminderDate: Date {
        option.reminderDate(dueDate: dueDate, customDate: customDate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Toggle("Remind me at", isOn: $isEnabled)
                        .accessibilityLabel("Remind me at")
                        .fixedSize()

                    Spacer(minLength: 8)

                    if isEnabled {
                        reminderPicker
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Remind me at", isOn: $isEnabled)
                        .accessibilityLabel("Remind me at")

                    if isEnabled {
                        reminderPicker
                    }
                }
            }

            if isEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Reminder: \(summary(for: reminderDate))")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)

                    if option == .custom {
                        DatePicker(
                            "Custom reminder",
                            selection: $customDate,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .accessibilityLabel("Custom reminder")

                        if let customReminderFootnote {
                            Text(customReminderFootnote)
                                .font(AppTypography.text(.caption))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.leading, 2)
            }
        }
    }

    private var reminderPicker: some View {
        Picker("Reminder", selection: $option) {
            ForEach(DeadlineReminderOption.allCases) { option in
                Text(option.title)
                    .tag(option)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .accessibilityLabel("Reminder")
    }

    private func summary(for date: Date, calendar: Calendar = .current) -> String {
        DeadlineReminderDisplay.dateSummary(for: date, calendar: calendar)
    }
}
