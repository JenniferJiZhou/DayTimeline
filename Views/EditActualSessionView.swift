import SwiftUI

struct EditActualSessionView: View {
    let store: CalendarStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: EditField?

    private let sessionID: UUID
    private let createsDuplicate: Bool
    private let originRawValue: String?
    private let linkedScheduledEventId: UUID?
    private let plannedOccurrenceStartTime: Date?
    private let plannedOccurrenceEndTime: Date?
    private let plannedTitleSnapshot: String?
    private let plannedCategoryNameSnapshot: String?
    private let plannedLocationSnapshot: String?
    private let plannedNoteSnapshot: String?

    @State private var title: String
    @State private var lastAutoFilledLinkedTitle: String?
    @State private var linkedItemSelection: LinkedTimeBlockItemSelection?
    @State private var selectedCategory: LifeCategory?
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var locationName: String
    @State private var note: String
    @State private var offTask: ActualOffTask?
    @State private var isShowingDeleteConfirmation = false

    init(
        store: CalendarStore,
        session: ActualSession,
        createsDuplicate: Bool = false
    ) {
        self.store = store
        self.createsDuplicate = createsDuplicate
        originRawValue = session.originRawValue
        sessionID = createsDuplicate ? UUID() : session.id
        linkedScheduledEventId = session.linkedScheduledEventId
        plannedOccurrenceStartTime = session.plannedOccurrenceStartTime
        plannedOccurrenceEndTime = session.plannedOccurrenceEndTime
        plannedTitleSnapshot = session.plannedTitleSnapshot
        plannedCategoryNameSnapshot = session.plannedCategoryNameSnapshot
        plannedLocationSnapshot = session.plannedLocationSnapshot
        plannedNoteSnapshot = session.plannedNoteSnapshot
        let linkedTitleSnapshot = session.linkedTaskTitleSnapshot
        let initialAutoFilledLinkedTitle = Self.initialAutoFilledLinkedTitle(
            title: session.title,
            linkedTitle: linkedTitleSnapshot
        )
        _title = State(initialValue: session.title)
        _lastAutoFilledLinkedTitle = State(initialValue: initialAutoFilledLinkedTitle)
        _linkedItemSelection = State(
            initialValue: LinkedTimeBlockItemSelection(
                kindRawValue: session.linkedTaskKindRaw,
                id: session.linkedTaskId,
                titleSnapshot: linkedTitleSnapshot,
                categoryNameSnapshot: session.linkedTaskCategoryNameSnapshot,
                dateSnapshot: session.linkedTaskDateSnapshot,
                deadlineOccurrenceDueDate: session.linkedDeadlineOccurrenceDueDate
            )
        )
        _selectedCategory = State(initialValue: session.category)
        _startTime = State(initialValue: session.startTime)
        _endTime = State(initialValue: session.endTime)
        _locationName = State(initialValue: session.locationName ?? "")
        _note = State(initialValue: session.note ?? "")
        _offTask = State(initialValue: session.offTask)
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

                CompactDateTimeRangePicker(
                    startTime: $startTime,
                    endTime: $endTime
                )

                if !isTimeRangeValid {
                    Text("End time must be later than start time.")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.red)
                }

                OffTaskEditor(configuration: $offTask, startTime: startTime, endTime: endTime,
                    color: selectedCategory.map { CategoryColor.color(for: $0.colorName) } ?? .gray)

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
        .calendarControlTint()
        .onAppear {
            focusedField = .title
        }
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
            "Delete this actual session?",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Actual Session", role: .destructive) {
                store.deleteActualSession(id: sessionID)
                dismiss()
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
        !trimmedTitle.isEmpty && isTimeRangeValid && selectedCategory != nil
            && offTask?.isValid(duration: endTime.timeIntervalSince(startTime)) != false
    }

    private func save() {
        guard canSave, let selectedCategory else {
            return
        }

        let session = ActualSession(
            id: sessionID,
            title: trimmedTitle,
            category: selectedCategory,
            startTime: startTime,
            endTime: endTime,
            note: optionalText(note),
            locationName: optionalText(locationName),
            linkedScheduledEventId: linkedScheduledEventId,
            plannedOccurrenceStartTime: plannedOccurrenceStartTime,
            plannedOccurrenceEndTime: plannedOccurrenceEndTime,
            plannedTitleSnapshot: plannedTitleSnapshot,
            plannedCategoryNameSnapshot: plannedCategoryNameSnapshot,
            plannedLocationSnapshot: plannedLocationSnapshot,
            plannedNoteSnapshot: plannedNoteSnapshot,
            linkedTaskKindRaw: linkedItemSelection?.kind.rawValue,
            linkedTaskId: linkedItemSelection?.id,
            linkedTaskTitleSnapshot: linkedItemSelection?.title,
            linkedTaskCategoryNameSnapshot: linkedItemSelection?.categoryName,
            linkedTaskDateSnapshot: linkedItemSelection?.date,
            linkedDeadlineOccurrenceDueDate: linkedItemSelection?.deadlineOccurrenceDueDate,
            originRawValue: originRawValue,
            offTask: offTask?.normalized(duration: endTime.timeIntervalSince(startTime))
        )

        if createsDuplicate {
            store.addActualSession(session)
        } else {
            store.updateActualSession(session)
        }
        dismiss()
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
}

private enum EditField: Hashable {
    case title
}
