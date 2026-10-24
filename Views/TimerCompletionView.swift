import OSLog
import SwiftData
import SwiftUI

struct TimerCompletionView: View {
    private static let performanceLog = Logger(
        subsystem: "DayTimeline", category: "TimerCompletionPerformance"
    )
    let store: CalendarStore
    let timer: PersistedActiveTimer

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var title: String
    @State private var lastAutoFilledLinkedTitle: String?
    @State private var linkedItemSelection: LinkedTimeBlockItemSelection?
    @State private var selectedCategory: LifeCategory?
    @State private var segments: [TimerCompletionSegment]
    @State private var projectProgressText = ""
    @State private var note = ""
    @State private var hasAttemptedSave = false
    @State private var isSaving = false
    @State private var saveErrorMessage: String?
    @State private var editingTimeField: TimerCompletionTimeField?
    @State private var discardStartedAt: ContinuousClock.Instant?

    init(store: CalendarStore, timer: PersistedActiveTimer) {
        self.store = store
        self.timer = timer

        let timerSegments = timer.activeSegments
        let fallbackStart = timer.startedAt ?? .now
        let fallbackEnd = max(timer.completedAt ?? .now, fallbackStart.addingTimeInterval(1))
        _title = State(initialValue: timer.title)
        _linkedItemSelection = State(initialValue: timer.linkedItemSelection)
        _selectedCategory = State(
            initialValue: Self.categoryFromTimer(timer, store: store)
                ?? store.categories.first { $0.name == "Other" }
                ?? store.categories.sorted { $0.sortOrder < $1.sortOrder }.first
        )
        _segments = State(initialValue: timerSegments.isEmpty
            ? [TimerCompletionSegment(start: fallbackStart, end: fallbackEnd)]
            : timerSegments.map { TimerCompletionSegment(start: $0.start, end: $0.end) }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("Title", text: Binding(
                        get: { CategoryNameFormatting.title(title, categoryName: selectedCategory?.name) },
                        set: { title = $0 }
                    ))
                        .font(AppTypography.text(.title2, weight: .semibold))
                        .textFieldStyle(.roundedBorder)

                    if hasAttemptedSave && trimmedTitle.isEmpty {
                        Text("Add a title before saving this session.")
                            .font(AppTypography.text(.caption))
                            .foregroundStyle(.red)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        LinkTaskProjectPickerControl(
                            store: store,
                            selection: $linkedItemSelection,
                            usesCompactRemoveButton: true,
                            onSelect: applyLinkedItemSelection
                        )
                    }

                    LifeCategoryPickerControl(
                        selectedCategory: $selectedCategory,
                        fallbackCategories: sortedCategories
                    )

                    if shouldShowProjectProgress {
                        projectProgressEditor
                    }

                    activeSegmentsSection

                    Text("Total active time · \(DateFormatting.formatDurationShort(totalActiveDuration))")
                        .font(AppTypography.text(.subheadline, weight: .semibold))
                        .foregroundStyle(areTimeRangesValid ? Color.secondary : Color.red)

                    if !areTimeRangesValid {
                        Text("Each segment must end after it starts and cannot overlap another segment.")
                            .font(AppTypography.text(.caption))
                            .foregroundStyle(.red)
                    }

                    if let saveErrorMessage {
                        Text(saveErrorMessage)
                            .font(AppTypography.text(.caption))
                            .foregroundStyle(.red)
                    }

                    NoteEditorView(text: $note, placeholder: "Note")
                        .frame(minHeight: 112)
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Save Session")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard", role: .destructive) {
                        discardTimer()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save to Timeline") {
                        saveSession()
                    }
                    .disabled(!canSave || isSaving)
                }
            }
            .sheet(item: $editingTimeField) { field in
                NavigationStack {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(field.title)
                            .font(AppTypography.text(.headline))

                        DatePicker(
                            field.title,
                            selection: timeBinding(for: field),
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .datePickerStyle(.graphical)
                        .labelsHidden()

                        Spacer()
                    }
                    .padding(24)
                    .navigationTitle(field.title)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                editingTimeField = nil
                            }
                        }
                    }
                }
            }
            .onChange(of: linkedItemSelection) { oldValue, newValue in
                clearProjectProgressIfNeeded(oldValue: oldValue, newValue: newValue)
            }
            .onAppear {
                Self.performanceLog.info("Save Session appeared")
            }
            .onDisappear {
                if let discardStartedAt {
                    let elapsed = String(describing: discardStartedAt.duration(to: .now))
                    Self.performanceLog.info("Discard sheet disappeared after \(elapsed, privacy: .public)")
                }
            }
        }
    }

    private var activeSegmentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(segments.count == 1 ? "Active Segment" : "Active Segments")
                .font(AppTypography.text(.subheadline, weight: .semibold))
                .foregroundStyle(.secondary)

            ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                VStack(alignment: .leading, spacing: 9) {
                    if segments.count > 1 {
                        Text("Segment \(index + 1)")
                            .font(AppTypography.text(.caption, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }

                    segmentTimeRangeRow(segment)

                    Text(DateFormatting.formatDurationShort(segment.end.timeIntervalSince(segment.start)))
                        .font(AppTypography.text(.caption, weight: .semibold))
                        .foregroundStyle(segment.end > segment.start ? Color.secondary : Color.red)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.secondary.opacity(0.07))
                )
            }
        }
    }

    private func segmentTimeRangeRow(_ segment: TimerCompletionSegment) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                timeButton(
                    text: formattedDateTime(segment.start, includeDate: true, within: segment),
                    field: TimerCompletionTimeField(segmentID: segment.id, boundary: .start)
                )
                Text("-").foregroundStyle(.secondary)
                timeButton(
                    text: formattedDateTime(
                        segment.end,
                        includeDate: !Calendar.current.isDate(segment.start, inSameDayAs: segment.end),
                        within: segment
                    ),
                    field: TimerCompletionTimeField(segmentID: segment.id, boundary: .end)
                )
            }

            VStack(alignment: .leading, spacing: 10) {
                timeButton(
                    text: formattedDateTime(segment.start, includeDate: true, within: segment),
                    field: TimerCompletionTimeField(segmentID: segment.id, boundary: .start)
                )
                Text("-")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                timeButton(
                    text: formattedDateTime(
                        segment.end,
                        includeDate: !Calendar.current.isDate(segment.start, inSameDayAs: segment.end),
                        within: segment
                    ),
                    field: TimerCompletionTimeField(segmentID: segment.id, boundary: .end)
                )
            }
        }
    }

    private var projectProgressEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add Progress")
                .font(AppTypography.text(.subheadline, weight: .semibold))
                .foregroundStyle(.secondary)

            TextEditor(text: $projectProgressText)
                .frame(minHeight: 82)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.secondary.opacity(0.08))
                )
                .overlay(alignment: .topLeading) {
                    if projectProgressText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("What moved forward?")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 16)
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    private func timeButton(
        text: String,
        field: TimerCompletionTimeField
    ) -> some View {
        Button {
            editingTimeField = field
        } label: {
            HStack {
                Text(text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Spacer(minLength: 8)

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.secondary.opacity(0.10))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func timeBinding(for field: TimerCompletionTimeField) -> Binding<Date> {
        Binding {
            guard let segment = segments.first(where: { $0.id == field.segmentID }) else {
                return .now
            }
            return field.boundary == .start ? segment.start : segment.end
        } set: { newValue in
            guard let index = segments.firstIndex(where: { $0.id == field.segmentID }) else {
                return
            }
            if field.boundary == .start {
                segments[index].start = newValue
            } else {
                segments[index].end = newValue
            }
        }
    }

    private func formattedDateTime(
        _ date: Date,
        includeDate: Bool,
        within segment: TimerCompletionSegment
    ) -> String {
        let calendar = Calendar.current
        let rangeCrossesYear = calendar.component(.year, from: segment.start) != calendar.component(.year, from: segment.end)
        let dateOutsideCurrentYear = calendar.component(.year, from: date) != calendar.component(.year, from: Date())
        let includesYear = rangeCrossesYear || dateOutsideCurrentYear

        if includeDate && includesYear {
            return date.formatted(.dateTime.year().month(.abbreviated).day().hour().minute())
        }

        if includeDate {
            return date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        }

        return date.formatted(.dateTime.hour().minute())
    }

    private var sortedCategories: [LifeCategory] {
        store.categories.sorted {
            if $0.sortOrder == $1.sortOrder {
                return $0.name < $1.name
            }

            return $0.sortOrder < $1.sortOrder
        }
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedNote: String? {
        let value = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private var shouldShowProjectProgress: Bool {
        linkedItemSelection?.kind == .project
            && !(linkedItemSelection?.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private var totalActiveDuration: TimeInterval {
        segments.reduce(0) { total, segment in
            total + max(0, segment.end.timeIntervalSince(segment.start))
        }
    }

    private var areTimeRangesValid: Bool {
        let sortedSegments = segments.sorted { $0.start < $1.start }
        guard !sortedSegments.isEmpty,
              sortedSegments.allSatisfy({ $0.end > $0.start })
        else {
            return false
        }

        return zip(sortedSegments, sortedSegments.dropFirst()).allSatisfy { previous, next in
            previous.end <= next.start
        }
    }

    private var canSave: Bool {
        !trimmedTitle.isEmpty && selectedCategory != nil && areTimeRangesValid
    }

    private func saveSession() {
        guard !isSaving else {
            return
        }
        hasAttemptedSave = true
        saveErrorMessage = nil

        guard canSave, let selectedCategory else {
            return
        }

        isSaving = true

        let resolvedCategory = resolvedCategoryForSave(selectedCategory)

        let sortedSegments = segments.sorted { $0.start < $1.start }
        let sessions = sortedSegments.enumerated().map { index, segment in
            ActualSession(
                id: UUID(),
                title: trimmedTitle,
                category: resolvedCategory,
                startTime: segment.start,
                endTime: segment.end,
                note: trimmedNote,
                locationName: nil,
                linkedScheduledEventId: nil,
                linkedTaskKindRaw: linkedItemSelection?.kind.rawValue,
                linkedTaskId: linkedItemSelection?.id,
                linkedTaskTitleSnapshot: linkedItemSelection?.title,
                linkedTaskCategoryNameSnapshot: linkedItemSelection?.categoryName,
                linkedTaskDateSnapshot: linkedItemSelection?.date,
                linkedDeadlineOccurrenceDueDate: linkedItemSelection?.deadlineOccurrenceDueDate,
                originRawValue: FocusTimerCompletionPolicy.originKey(
                    sharedSessionID: timer.sharedSessionID,
                    localTimerID: timer.idValue,
                    segmentIndex: index
                )
            )
        }
        let didSave = store.saveTimerCompletion(
            sessions: sessions,
            linkedItemSelection: linkedItemSelection,
            projectProgressText: projectProgressText,
            completedAt: sortedSegments.last?.end ?? .now,
            timer: timer
        )
        guard didSave else {
            isSaving = false
            saveErrorMessage = "The session could not be saved. Please try again."
            return
        }
        dismiss()
    }

    private func applyLinkedItemSelection(_ selection: LinkedTimeBlockItemSelection) {
        applyLinkedTitleIfNeeded(selection.title)

        if let suggestedCategory = selection.suggestedLifeCategory(in: sortedCategories) {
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

    private func clearProjectProgressIfNeeded(
        oldValue: LinkedTimeBlockItemSelection?,
        newValue: LinkedTimeBlockItemSelection?
    ) {
        let sameProject = oldValue?.kind == .project
            && newValue?.kind == .project
            && oldValue?.id == newValue?.id

        if !sameProject {
            projectProgressText = ""
        }
    }

    private func discardTimer() {
        removeTimerAndDismiss()
    }

    private func removeTimerAndDismiss() {
        let diagnosticStart = StartupPerformance.begin("TimerCompletion.discard")
        defer { StartupPerformance.end("TimerCompletion.discard", since: diagnosticStart) }
        let startedAt = ContinuousClock.now
        discardStartedAt = startedAt
        Self.performanceLog.info("Discard tapped; context has pending changes: \(modelContext.hasChanges)")
        modelContext.delete(timer)
        let deleteElapsed = String(describing: startedAt.duration(to: .now))
        Self.performanceLog.info("Discard delete returned after \(deleteElapsed, privacy: .public)")
        let saveStartedAt = ContinuousClock.now
        do {
            try modelContext.save()
        } catch {
            Self.performanceLog.error("Discard save failed: \(String(describing: error), privacy: .private)")
            assertionFailure("Unable to clear active timer: \(error)")
        }
        let saveElapsed = String(describing: saveStartedAt.duration(to: .now))
        Self.performanceLog.info("Discard save returned after \(saveElapsed, privacy: .public); requesting dismissal")
        dismiss()
    }

    private static func categoryFromTimer(
        _ timer: PersistedActiveTimer,
        store: CalendarStore
    ) -> LifeCategory? {
        guard let categoryName = timer.categoryName,
              let symbolName = timer.categorySymbolName,
              let colorName = timer.categoryColorName
        else {
            return nil
        }

        if let exactMatch = store.categories.first(where: { $0.name == categoryName }) {
            return exactMatch
        }

        let leafName = categoryName
            .split(separator: "/")
            .last
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

        if let leafName,
           let leafMatch = store.categories.first(where: {
               $0.name == leafName
                   && $0.symbolName == symbolName
                   && $0.colorName == colorName
           }) {
            return leafMatch
        }

        return LifeCategory(
            id: UUID(),
            name: categoryName,
            symbolName: symbolName,
            colorName: colorName,
            sortOrder: 0
        )
    }

    private func resolvedCategoryForSave(_ category: LifeCategory) -> LifeCategory {
        if let exactMatch = store.categories.first(where: { $0.name == category.name }) {
            return exactMatch
        }

        let leafName = category.name
            .split(separator: "/")
            .last
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

        if let leafName,
           let leafMatch = store.categories.first(where: {
               $0.name == leafName
                   && $0.symbolName == category.symbolName
                   && $0.colorName == category.colorName
           }) {
            return leafMatch
        }

        return category
    }
}

private struct TimerCompletionSegment: Identifiable {
    let id: UUID
    var start: Date
    var end: Date

    init(id: UUID = UUID(), start: Date, end: Date) {
        self.id = id
        self.start = start
        self.end = end
    }
}

private struct TimerCompletionTimeField: Identifiable {
    enum Boundary {
        case start
        case end
    }

    let segmentID: UUID
    let boundary: Boundary

    var id: String {
        "\(segmentID.uuidString)-\(boundary == .start ? "start" : "end")"
    }

    var title: String {
        switch boundary {
        case .start:
            "Start Time"
        case .end:
            "End Time"
        }
    }
}
