import SwiftData
import SwiftUI

struct TimelineItemDetailView: View {
    @Environment(TimelineSessionInteraction.self) private var sessionInteraction
    let store: CalendarStore
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingDeleteConfirmation = false
    @State private var isShowingArchiveError = false
    @State private var unlinkError: String?
    @State private var logActualDraft: LogActualDraft?
    @State private var duplicateActualSession: ActualSession?
    @State private var duplicateScheduledEventDraft: ScheduledEventDuplicateDraft?
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var personalTaskItems: [PersistedPersonalTaskItem]

    var item: SelectedTimelineItem
    var onEdit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let detail {
                    ScrollView {
                        detailContent(detail)
                    }
                } else {
                    ContentUnavailableView(
                        "Item Not Found",
                        systemImage: "calendar.badge.exclamationmark",
                        description: Text("This timeline item may have already been deleted.")
                    )
                }
            }

            Divider()

            HStack {
                if detail != nil {
                    Button("Delete", role: .destructive) {
                        isShowingDeleteConfirmation = true
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }

                Spacer()

                if detail != nil {
                    if canDuplicateTimelineItem {
                        Button("Duplicate") {
                            presentDuplicateTimelineItem()
                        }
                        .buttonStyle(.bordered)
                    }

                    Button("Edit", action: onEdit)
                        .buttonStyle(.bordered)

                    if canLogActual {
                        Button("Log Actual") {
                            presentLogActualDialog()
                        }
                        .calendarProminentButtonStyle()
                    }
                }
            }
            .padding()
        }
        .interactiveDismissDisabled(false)
        .calendarControlTint()
        .overlay(alignment: .bottom) { TimelineSessionUndoNotice(interaction: sessionInteraction) }
        .alert("Could Not Remove Link", isPresented: Binding(get: { unlinkError != nil }, set: { if !$0 { unlinkError = nil } })) { Button("OK") { unlinkError = nil } } message: { Text(unlinkError ?? "") }
        .alert("Could Not Save", isPresented: $isShowingArchiveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The plan was not changed. Please try again.")
        }
        .presentationDragIndicator(.visible)
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            if canDeleteRecurringScheduledOccurrence, let occurrenceContext = scheduledOccurrenceContext {
                Button("Delete This Occurrence", role: .destructive) {
                    deleteScheduledOccurrence(startingAt: occurrenceContext.startTime)
                }

                Button("Delete This and Future Occurrences", role: .destructive) {
                    deleteScheduledOccurrencesFrom(startingAt: occurrenceContext.startTime)
                }
            } else {
                Button("Delete", role: .destructive) {
                    deleteItem()
                }
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone.")
        }
        .sheet(item: $logActualDraft) { draft in
            LogActualDialogView(
                store: store,
                draft: draft,
                categories: store.categories,
                onCancel: {
                    logActualDraft = nil
                },
                onLog: { title, category, startTime, endTime, locationName, note, projectProgressText, linkedItemSelection, offTask in
                    logActual(
                        draft: draft,
                        title: title,
                        category: category,
                        startTime: startTime,
                        endTime: endTime,
                        locationName: locationName,
                        note: note,
                        projectProgressText: projectProgressText,
                        linkedItemSelection: linkedItemSelection,
                        offTask: offTask
                    )
                }
            )
            .presentationDetents([.height(560), .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $duplicateActualSession) { session in
            NavigationStack {
                EditActualSessionView(
                    store: store,
                    session: session,
                    createsDuplicate: true
                )
                .navigationTitle("New Session")
            }
        }
        .sheet(item: $duplicateScheduledEventDraft) { draft in
            NavigationStack {
                EditScheduledEventView(
                    store: store,
                    event: draft.event,
                    occurrenceContext: draft.occurrenceContext,
                    createsDuplicate: true
                )
                .navigationTitle("New Scheduled Event")
            }
        }
    }

    private func detailContent(_ detail: TimelineItemDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if case let .actualSession(id) = item, store.actualSession(id: id)?.linkedScheduledEventId != nil {
                Button {
                    do { sessionInteraction.publishAssociation(try store.unlinkActualSession(id)) }
                    catch { unlinkError = error.localizedDescription }
                } label: { Label("Remove Plan Link", systemImage: "link.badge.plus") }
                .buttonStyle(.bordered)
            }
            if case let .scheduledEvent(id, occurrence) = item,
               let event = store.scheduledEvent(id: id) {
                let start = occurrence?.startTime ?? event.startTime
                let archived = event.isArchived(startingAt: start)
                Button {
                    if store.setScheduledEventArchived(id: id, occurrenceStartTime: start, archived: !archived) {
                        dismiss()
                    } else {
                        isShowingArchiveError = true
                    }
                } label: {
                    Label(archived ? "Restore Plan" : "Archive Plan", systemImage: archived ? "arrow.uturn.backward" : "archivebox")
                }
                .buttonStyle(.bordered)
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(CategoryNameFormatting.title(detail.title, categoryName: detail.categoryName))
                            .font(AppTypography.text(.title2, weight: .semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)

                        Spacer(minLength: 8)

                        categoryChip(
                            name: detail.categoryName,
                            colorName: detail.categoryColorName
                        )
                        .layoutPriority(2)
                    }

                    Text(detail.typeName)
                        .font(AppTypography.text(.subheadline, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Close details")
            }

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                if detail.isAllDay {
                    detailRow("All-day", value: formattedAllDayRange(from: detail.startTime, to: detail.endTime))
                    detailRow("Duration", value: allDayDurationText(from: detail.startTime, to: detail.endTime))
                } else {
                    detailValue(
                        formattedDateTimeRange(from: detail.startTime, to: detail.endTime),
                        accessibilityLabel: "Time \(formattedDateTimeRange(from: detail.startTime, to: detail.endTime))"
                    )
                    detailRow(
                        "Duration",
                        value: DateFormatting.formatDurationShort(
                            detail.endTime.timeIntervalSince(detail.startTime)
                        )
                    )
                }

                if let locationName = detail.locationName {
                    detailRow("Location", value: locationName)
                }

                if let repeatSummary = detail.repeatSummary {
                    detailRow("Repeat", value: repeatSummary)
                }
            }

            if case let .actualSession(id) = item, let session = store.actualSession(id: id) {
                ActualOffTaskDetailEditor(store: store, session: session)
                    .id(session.id)
            }

            if let workingOn = detail.workingOn {
                workingOnCard(workingOn)
            }

            if let note = detail.note {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Note")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)

                    Text(note)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }

            if let linkedPlan = detail.linkedPlan {
                linkedPlanCard(linkedPlan)
            } else if detail.isLinkedToScheduledEvent {
                Label("Linked to scheduled event", systemImage: "link")
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: 620, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func detailRow(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AppTypography.text(.caption))
                .foregroundStyle(.secondary)

            Text(value)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func detailValue(_ value: String, accessibilityLabel: String) -> some View {
        Text(value)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(accessibilityLabel)
    }

    private func workingOnCard(_ workingOn: TimelineWorkingOn) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Working on", systemImage: workingOn.symbolName)
                .font(AppTypography.text(.caption, weight: .semibold))
                .foregroundStyle(workingOn.tintColor)

            Text(workingOn.title)
                .font(AppTypography.text(.subheadline, weight: .semibold))
                .lineLimit(2)

            if let metadataText = workingOnMetadataText(workingOn) {
                Text(metadataText)
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.quaternary)
        }
    }

    private func linkedPlanCard(_ plan: TimelineLinkedPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("Linked Plan", systemImage: "calendar")
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Text(plan.originalPlanExists ? "Original exists" : "Snapshot")
                    .font(AppTypography.text(.caption2, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }

            Text(CategoryNameFormatting.title(plan.title, categoryName: plan.categoryName))
                .font(AppTypography.text(.subheadline, weight: .semibold))
                .lineLimit(2)

            if let timeText = linkedPlanTimeText(plan) {
                Text(timeText)
                    .font(AppTypography.number(.footnote))
                    .foregroundStyle(.secondary)
            }

            if let metadataText = linkedPlanMetadataText(plan) {
                Text(metadataText)
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if let note = plan.notePreview {
                Text(note)
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.quaternary)
        }
    }

    private func categoryChip(name: String, colorName: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(CategoryColor.color(for: colorName))
                .frame(width: 7, height: 7)

            Text(CategoryNameFormatting.displayName(name))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(AppTypography.text(.caption, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(.quaternary.opacity(0.6), in: Capsule())
        .accessibilityLabel("Category \(CategoryNameFormatting.displayName(name))")
    }

    private func formattedDateTime(_ date: Date, includeYear: Bool) -> String {
        let datePart = includeYear
            ? date.formatted(.dateTime.month(.abbreviated).day().year())
            : date.formatted(.dateTime.month(.abbreviated).day())
        let timePart = DateFormatting.clockTime24Hour(date)
        return "\(datePart), \(timePart)"
    }

    private func formattedDateTimeRange(from startTime: Date, to endTime: Date) -> String {
        let includeYear = shouldShowYear(from: startTime, to: endTime)

        if Calendar.current.isDate(startTime, inSameDayAs: endTime) {
            return "\(formattedDateTime(startTime, includeYear: includeYear)) - \(DateFormatting.clockTime24Hour(endTime))"
        }

        return "\(formattedDateTime(startTime, includeYear: includeYear)) - \(formattedDateTime(endTime, includeYear: includeYear))"
    }

    private func shouldShowYear(from startTime: Date, to endTime: Date) -> Bool {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        let startYear = calendar.component(.year, from: startTime)
        let endYear = calendar.component(.year, from: endTime)
        return startYear != currentYear || endYear != currentYear || startYear != endYear
    }

    private func deleteItem() {
        switch item {
        case let .scheduledEvent(id, _):
            store.deleteScheduledEvent(id: id)
        case let .actualSession(id):
            store.deleteActualSession(id: id)
        }

        dismiss()
    }

    private func deleteScheduledOccurrence(startingAt occurrenceStartTime: Date) {
        guard case let .scheduledEvent(id, _) = item else {
            return
        }

        store.deleteScheduledEventOccurrence(
            id: id,
            occurrenceStartTime: occurrenceStartTime
        )
        dismiss()
    }

    private func deleteScheduledOccurrencesFrom(startingAt occurrenceStartTime: Date) {
        guard case let .scheduledEvent(id, _) = item else {
            return
        }

        store.deleteScheduledEventOccurrencesFrom(
            id: id,
            occurrenceStartTime: occurrenceStartTime
        )
        dismiss()
    }

    private func presentLogActualDialog() {
        guard case let .scheduledEvent(id, occurrence) = item,
              let event = store.scheduledEvent(id: id),
              !event.isAllDay
        else {
            return
        }

        let startTime = occurrence?.startTime ?? event.startTime
        let eventEndTime = occurrence?.endTime ?? event.endTime
        let endTime = eventEndTime > startTime
            ? eventEndTime
            : startTime.addingTimeInterval(60 * 60)
        let inheritedLinkedItemSelection = LinkedTimeBlockItemSelection(
            kindRawValue: event.linkedTaskKindRaw,
            id: event.linkedTaskId,
            titleSnapshot: event.linkedTaskTitleSnapshot,
            categoryNameSnapshot: event.linkedTaskCategoryNameSnapshot,
            dateSnapshot: event.linkedTaskDateSnapshot,
            deadlineOccurrenceDueDate: event.linkedDeadlineOccurrenceDueDate
        )

        logActualDraft = LogActualDraft(
            eventID: event.id,
            title: event.title,
            category: event.category,
            note: event.note,
            locationName: event.locationName,
            plannedOccurrenceStartTime: startTime,
            plannedOccurrenceEndTime: endTime,
            plannedTitleSnapshot: event.title,
            plannedCategoryNameSnapshot: event.category.name,
            plannedLocationSnapshot: event.locationName,
            plannedNoteSnapshot: event.note,
            linkedItemSelection: inheritedLinkedItemSelection,
            startTime: startTime,
            endTime: endTime
        )
    }

    private var canDuplicateTimelineItem: Bool {
        switch item {
        case let .actualSession(id):
            return store.actualSession(id: id) != nil
        case let .scheduledEvent(id, _):
            return store.scheduledEvent(id: id) != nil
        }
    }

    private func presentDuplicateTimelineItem() {
        switch item {
        case let .actualSession(id):
            duplicateActualSession = store.actualSession(id: id)
        case let .scheduledEvent(id, occurrenceContext):
            guard let event = store.scheduledEvent(id: id) else { return }
            duplicateScheduledEventDraft = ScheduledEventDuplicateDraft(
                event: event,
                occurrenceContext: occurrenceContext
            )
        }
    }

    private func logActual(
        draft: LogActualDraft,
        title: String,
        category: LifeCategory,
        startTime: Date,
        endTime: Date,
        locationName: String?,
        note: String?,
        projectProgressText: String,
        linkedItemSelection: LinkedTimeBlockItemSelection?,
        offTask: ActualOffTask?
    ) {
        guard endTime > startTime else {
            return
        }

        store.addActualSession(
            ActualSession(
                id: UUID(),
                title: title,
                category: category,
                startTime: startTime,
                endTime: endTime,
                note: note,
                locationName: locationName,
                linkedScheduledEventId: draft.eventID,
                plannedOccurrenceStartTime: draft.plannedOccurrenceStartTime,
                plannedOccurrenceEndTime: draft.plannedOccurrenceEndTime,
                plannedTitleSnapshot: draft.plannedTitleSnapshot,
                plannedCategoryNameSnapshot: draft.plannedCategoryNameSnapshot,
                plannedLocationSnapshot: draft.plannedLocationSnapshot,
                plannedNoteSnapshot: draft.plannedNoteSnapshot,
                linkedTaskKindRaw: linkedItemSelection?.kind.rawValue,
                linkedTaskId: linkedItemSelection?.id,
                linkedTaskTitleSnapshot: linkedItemSelection?.title,
                linkedTaskCategoryNameSnapshot: linkedItemSelection?.categoryName,
                linkedTaskDateSnapshot: linkedItemSelection?.date,
                linkedDeadlineOccurrenceDueDate: linkedItemSelection?.deadlineOccurrenceDueDate,
                offTask: offTask
            )
        )
        store.addProjectProgressEntry(
            for: linkedItemSelection,
            text: projectProgressText,
            at: endTime
        )

        logActualDraft = nil
        DispatchQueue.main.async {
            dismiss()
        }
    }

    private var detail: TimelineItemDetail? {
        switch item {
        case let .scheduledEvent(id, occurrence):
            guard let event = store.scheduledEvent(id: id) else {
                return nil
            }

            return TimelineItemDetail(
                title: event.title,
                typeName: "Scheduled",
                categoryName: event.category.name,
                categoryColorName: event.category.colorName,
                startTime: occurrence?.startTime ?? event.startTime,
                endTime: occurrence?.endTime ?? event.endTime,
                locationName: event.locationName,
                note: event.note,
                repeatSummary: event.repeatSummary(),
                isAllDay: event.isAllDay,
                isLinkedToScheduledEvent: false,
                workingOn: workingOnSnapshot(
                    kindRaw: event.linkedTaskKindRaw,
                    id: event.linkedTaskId,
                    titleSnapshot: event.linkedTaskTitleSnapshot,
                    categoryNameSnapshot: event.linkedTaskCategoryNameSnapshot,
                    dateSnapshot: event.linkedTaskDateSnapshot,
                    fallbackCategory: event.category,
                    deadlineOccurrenceDueDate: event.linkedDeadlineOccurrenceDueDate
                ),
                linkedPlan: nil
            )

        case let .actualSession(id):
            guard let session = store.actualSession(id: id) else {
                return nil
            }

            return TimelineItemDetail(
                title: session.title,
                typeName: "Actual",
                categoryName: session.category.name,
                categoryColorName: session.category.colorName,
                startTime: session.startTime,
                endTime: session.endTime,
                locationName: session.locationName,
                note: session.note,
                repeatSummary: nil,
                isAllDay: false,
                isLinkedToScheduledEvent: session.linkedScheduledEventId != nil,
                workingOn: workingOnSnapshot(
                    kindRaw: session.linkedTaskKindRaw,
                    id: session.linkedTaskId,
                    titleSnapshot: session.linkedTaskTitleSnapshot,
                    categoryNameSnapshot: session.linkedTaskCategoryNameSnapshot,
                    dateSnapshot: session.linkedTaskDateSnapshot,
                    fallbackCategory: session.category,
                    deadlineOccurrenceDueDate: session.linkedDeadlineOccurrenceDueDate
                ),
                linkedPlan: linkedPlanSnapshot(for: session)
            )
        }
    }

    private func linkedPlanSnapshot(for session: ActualSession) -> TimelineLinkedPlan? {
        let hasSnapshot = session.plannedOccurrenceStartTime != nil
            || session.plannedOccurrenceEndTime != nil
            || session.plannedTitleSnapshot != nil
            || session.plannedCategoryNameSnapshot != nil
            || session.plannedLocationSnapshot != nil
            || session.plannedNoteSnapshot != nil

        guard hasSnapshot else {
            return nil
        }

        let originalPlanExists = session.linkedScheduledEventId.flatMap { id in
            store.scheduledEvent(id: id)
        } != nil

        return TimelineLinkedPlan(
            title: session.plannedTitleSnapshot ?? "Linked plan",
            startTime: session.plannedOccurrenceStartTime,
            endTime: session.plannedOccurrenceEndTime,
            categoryName: session.plannedCategoryNameSnapshot,
            locationName: session.plannedLocationSnapshot,
            notePreview: session.plannedNoteSnapshot,
            originalPlanExists: originalPlanExists
        )
    }

    private func workingOnSnapshot(
        kindRaw: String?,
        id: String?,
        titleSnapshot: String?,
        categoryNameSnapshot: String?,
        dateSnapshot: Date?,
        fallbackCategory: LifeCategory,
        deadlineOccurrenceDueDate: Date?
    ) -> TimelineWorkingOn? {
        guard let kindRaw,
              let kind = LinkedTimeBlockItemKind(rawValue: kindRaw),
              let titleSnapshot
        else {
            return nil
        }

        let title = titleSnapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return nil
        }

        let trimmedCategoryName = categoryNameSnapshot?.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = kind == .due
            ? (deadlineOccurrenceDueDate ?? dateSnapshot)
            : dateSnapshot
        let metadata = LinkedTaskDisplayResolver.metadata(
            kind: kind,
            id: id,
            titleSnapshot: title,
            categoryNameSnapshot: trimmedCategoryName,
            personalTaskItems: personalTaskItems,
            lifeCategories: store.categories,
            fallbackCategory: fallbackCategory
        )

        return TimelineWorkingOn(
            kind: kind,
            title: title,
            categoryName: trimmedCategoryName?.isEmpty == false ? trimmedCategoryName : nil,
            date: date,
            symbolName: metadata?.symbolName ?? kind.symbolName,
            tintColor: metadata?.tintColor ?? kind.tintColor
        )
    }

    private var scheduledOccurrenceContext: ScheduledOccurrenceContext? {
        guard case let .scheduledEvent(_, occurrence) = item else {
            return nil
        }

        return occurrence
    }

    private var canDeleteRecurringScheduledOccurrence: Bool {
        guard case let .scheduledEvent(id, occurrence) = item,
              occurrence != nil,
              let event = store.scheduledEvent(id: id)
        else {
            return false
        }

        return event.repeatRule.isRepeating
    }

    private var canLogActual: Bool {
        guard case let .scheduledEvent(id, _) = item,
              let event = store.scheduledEvent(id: id)
        else {
            return false
        }

        return !event.isAllDay
    }

    private var deleteDialogTitle: String {
        canDeleteRecurringScheduledOccurrence
            ? "Delete Repeating Event"
            : "Delete this item?"
    }

    private func formattedAllDayRange(from startTime: Date, to endTime: Date) -> String {
        let calendar = Calendar.current
        let startDate = calendar.startOfDay(for: startTime)
        let exclusiveEnd = calendar.startOfDay(for: endTime)
        let inclusiveEnd = calendar.date(byAdding: .day, value: -1, to: exclusiveEnd) ?? startDate
        let startText = startDate.formatted(.dateTime.month(.abbreviated).day().year())
        let endText = inclusiveEnd.formatted(.dateTime.month(.abbreviated).day().year())

        return calendar.isDate(startDate, inSameDayAs: inclusiveEnd)
            ? startText
            : "\(startText) - \(endText)"
    }

    private func allDayDurationText(from startTime: Date, to endTime: Date) -> String {
        let calendar = Calendar.current
        let dayCount = max(
            calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: startTime),
                to: calendar.startOfDay(for: endTime)
            ).day ?? 1,
            1
        )

        return dayCount == 1 ? "1 day" : "\(dayCount) days"
    }

    private func linkedPlanTimeText(_ plan: TimelineLinkedPlan) -> String? {
        guard let startTime = plan.startTime, let endTime = plan.endTime else {
            return nil
        }

        let dateText = startTime.formatted(.dateTime.month(.abbreviated).day())
        let timeText = DateFormatting.timeRange(from: startTime, to: endTime)
        return "\(dateText) · \(timeText)"
    }

    private func linkedPlanMetadataText(_ plan: TimelineLinkedPlan) -> String? {
        let values = [
            plan.categoryName.map(CategoryNameFormatting.displayName),
            plan.locationName,
        ]
        .compactMap { value -> String? in
            guard let value, !value.isEmpty else {
                return nil
            }

            return value
        }

        guard !values.isEmpty else {
            return nil
        }

        return values.joined(separator: " · ")
    }

    private func workingOnMetadataText(_ workingOn: TimelineWorkingOn) -> String? {
        let dateText = workingOn.date.map {
            compactWorkingOnDate($0, includesTime: workingOn.kind == .due && hasMeaningfulTime($0))
        }
        let rawValues: [String?]

        if workingOn.kind == .due {
            rawValues = [
                workingOn.kind.linkDisplayLabel,
                dateText,
                workingOn.categoryName.map(CategoryNameFormatting.displayName),
            ]
        } else {
            rawValues = [
                workingOn.kind.linkDisplayLabel,
                workingOn.categoryName.map(CategoryNameFormatting.displayName),
                dateText,
            ]
        }

        let values = rawValues
        .compactMap { value -> String? in
            guard let value, !value.isEmpty else {
                return nil
            }

            return value
        }

        guard !values.isEmpty else {
            return nil
        }

        return values.joined(separator: " · ")
    }

    private func compactWorkingOnDate(_ date: Date, includesTime: Bool) -> String {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let month = components.month ?? 1
        let day = components.day ?? 1
        let dateText: String

        if components.year == currentYear {
            dateText = "\(month)/\(day)"
        } else {
            dateText = "\((components.year ?? currentYear))/\(month)/\(day)"
        }

        guard includesTime else {
            return dateText
        }

        return "\(dateText), \(DateFormatting.clockTime24Hour(date))"
    }

    private func hasMeaningfulTime(_ date: Date) -> Bool {
        let components = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        return (components.hour ?? 0) != 0
            || (components.minute ?? 0) != 0
            || (components.second ?? 0) != 0
    }
}

private struct TimelineItemDetail {
    var title: String
    var typeName: String
    var categoryName: String
    var categoryColorName: String
    var startTime: Date
    var endTime: Date
    var locationName: String?
    var note: String?
    var repeatSummary: String?
    var isAllDay: Bool
    var isLinkedToScheduledEvent: Bool
    var workingOn: TimelineWorkingOn?
    var linkedPlan: TimelineLinkedPlan?
}

private struct TimelineWorkingOn {
    var kind: LinkedTimeBlockItemKind
    var title: String
    var categoryName: String?
    var date: Date?
    var symbolName: String
    var tintColor: Color
}

private struct TimelineLinkedPlan {
    var title: String
    var startTime: Date?
    var endTime: Date?
    var categoryName: String?
    var locationName: String?
    var notePreview: String?
    var originalPlanExists: Bool
}

private struct ScheduledEventDuplicateDraft: Identifiable {
    let id = UUID()
    var event: ScheduledEvent
    var occurrenceContext: ScheduledOccurrenceContext?
}

struct LogActualDraft: Identifiable {
    let id = UUID()
    var eventID: UUID
    var title: String
    var category: LifeCategory
    var note: String?
    var locationName: String?
    var plannedOccurrenceStartTime: Date
    var plannedOccurrenceEndTime: Date
    var plannedTitleSnapshot: String
    var plannedCategoryNameSnapshot: String
    var plannedLocationSnapshot: String?
    var plannedNoteSnapshot: String?
    var linkedItemSelection: LinkedTimeBlockItemSelection?
    var startTime: Date
    var endTime: Date

    static func scheduledOccurrence(_ occurrence: ScheduledEventOccurrence) -> LogActualDraft {
        let event = occurrence.event
        let linkedItemSelection = LinkedTimeBlockItemSelection(
            kindRawValue: event.linkedTaskKindRaw,
            id: event.linkedTaskId,
            titleSnapshot: event.linkedTaskTitleSnapshot,
            categoryNameSnapshot: event.linkedTaskCategoryNameSnapshot,
            dateSnapshot: event.linkedTaskDateSnapshot,
            deadlineOccurrenceDueDate: event.linkedDeadlineOccurrenceDueDate
        )

        return LogActualDraft(
            eventID: event.id,
            title: event.title,
            category: event.category,
            note: event.note,
            locationName: event.locationName,
            plannedOccurrenceStartTime: occurrence.occurrenceStartTime,
            plannedOccurrenceEndTime: occurrence.occurrenceEndTime,
            plannedTitleSnapshot: event.title,
            plannedCategoryNameSnapshot: event.category.name,
            plannedLocationSnapshot: event.locationName,
            plannedNoteSnapshot: event.note,
            linkedItemSelection: linkedItemSelection,
            startTime: occurrence.occurrenceStartTime,
            endTime: occurrence.occurrenceEndTime
        )
    }
}

struct LogActualDialogView: View {
    @Environment(TimelineSessionInteraction.self) private var sessionInteraction
    let store: CalendarStore

    var draft: LogActualDraft
    var categories: [LifeCategory]
    var onCancel: () -> Void
    var onSkip: (() -> Void)?
    var onLog: (String, LifeCategory, Date, Date, String?, String?, String, LinkedTimeBlockItemSelection?, ActualOffTask?) -> Void

    @State private var title: String
    @State private var lastAutoFilledLinkedTitle: String?
    @State private var linkedItemSelection: LinkedTimeBlockItemSelection?
    @State private var selectedCategory: LifeCategory?
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var locationName: String
    @State private var note: String
    @State private var projectProgressText = ""
    @State private var offTask: ActualOffTask?
    @State private var isChoosingExistingActual = false
    @State private var didLinkExistingActual = false

    init(
        store: CalendarStore,
        draft: LogActualDraft,
        categories: [LifeCategory],
        onCancel: @escaping () -> Void,
        onSkip: (() -> Void)? = nil,
        onLog: @escaping (String, LifeCategory, Date, Date, String?, String?, String, LinkedTimeBlockItemSelection?, ActualOffTask?) -> Void
    ) {
        self.store = store
        self.draft = draft
        self.categories = categories
        self.onCancel = onCancel
        self.onSkip = onSkip
        self.onLog = onLog
        _title = State(initialValue: draft.title)
        _linkedItemSelection = State(initialValue: draft.linkedItemSelection)
        _selectedCategory = State(initialValue: draft.category)
        _startTime = State(initialValue: draft.startTime)
        _endTime = State(initialValue: draft.endTime)
        _locationName = State(initialValue: draft.locationName ?? "")
        _note = State(initialValue: draft.note ?? "")
    }

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            Text("Log Actual")
                .font(AppTypography.text(.headline))

            Button {
                isChoosingExistingActual = true
            } label: { Label("Choose Existing Actual", systemImage: "calendar.badge.checkmark") }
            .buttonStyle(.bordered)

            VStack(alignment: .leading, spacing: 10) {
                TextField("Title", text: $title)
                    .textFieldStyle(.roundedBorder)

                LinkTaskProjectPickerControl(
                    store: store,
                    selection: $linkedItemSelection,
                    onSelect: applyLinkedItemSelection
                )

                LifeCategoryPickerControl(
                    selectedCategory: $selectedCategory,
                    fallbackCategories: categoryOptions
                )
            }

            HStack(spacing: 8) {
                Text(startTime.formatted(.dateTime.month(.abbreviated).day()))
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 58, alignment: .leading)

                DatePicker("Start", selection: $startTime, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)

                Text("-")
                    .foregroundStyle(.secondary)

                DatePicker("End", selection: $endTime, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)

                Spacer(minLength: 8)

                Text(durationText)
                    .font(AppTypography.number(.subheadline))
                    .foregroundColor(isValidTimeRange ? .secondary : .red)
                    .lineLimit(1)
            }

            if !isValidTimeRange {
                Text("End time must be after start time.")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.red)
            }

            OffTaskEditor(configuration: $offTask, startTime: startTime, endTime: endTime,
                color: CategoryColor.color(for: resolvedSelectedCategory.colorName))

            projectProgressEditor

            NoteEditorView(text: $note, placeholder: "Note")
                .frame(minHeight: 78)
                .accessibilityLabel("Note")

            HStack(spacing: 8) {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(.secondary)

                TextField("Add location", text: $locationName)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                if let onSkip {
                    Button("Skip", role: .destructive, action: onSkip)
                        .buttonStyle(.bordered)
                }

                Spacer()

                Button("Cancel", action: onCancel)
                    .buttonStyle(.bordered)

                Button("Log") {
                    onLog(
                        normalizedTitle,
                        resolvedSelectedCategory,
                        startTime,
                        endTime,
                        normalizedLocationName,
                        normalizedNote,
                        projectProgressText,
                        linkedItemSelection,
                        offTask?.normalized(duration: endTime.timeIntervalSince(startTime))
                    )
                }
                .calendarProminentButtonStyle()
                .disabled(!isValidTimeRange || offTask?.isValid(duration: endTime.timeIntervalSince(startTime)) == false)
            }
        }
        .padding()
        }
        .frame(minWidth: 360, idealWidth: 460, maxWidth: 520)
        .frame(idealHeight: 560)
        .calendarControlTint()
        .sheet(isPresented: $isChoosingExistingActual, onDismiss: {
            if didLinkExistingActual { onCancel() }
        }) {
            if let event = store.scheduledEvent(id: draft.eventID) {
                ActualSessionCalendarPickerView(store: store, plan: ScheduledPlanLink(event: event, start: draft.plannedOccurrenceStartTime, end: draft.plannedOccurrenceEndTime)) {
                    didLinkExistingActual = true
                }
                .environment(sessionInteraction)
            }
        }
        .onChange(of: startTime) { _, newStartTime in
            if endTime <= newStartTime {
                endTime = newStartTime.addingTimeInterval(defaultDuration)
            }
        }
    }

    private var categoryOptions: [LifeCategory] {
        let sortedCategories = categories.sorted { $0.sortOrder < $1.sortOrder }
        if sortedCategories.contains(where: { $0.id == draft.category.id }) {
            return sortedCategories
        }

        return [draft.category] + sortedCategories
    }

    private var resolvedSelectedCategory: LifeCategory {
        selectedCategory ?? draft.category
    }

    private var normalizedTitle: String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty ? draft.title : trimmedTitle
    }

    private var isValidTimeRange: Bool {
        endTime > startTime
    }

    private var defaultDuration: TimeInterval {
        max(15 * 60, min(draft.endTime.timeIntervalSince(draft.startTime), 2 * 60 * 60))
    }

    private var normalizedLocationName: String? {
        let trimmedLocation = locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedLocation.isEmpty ? nil : trimmedLocation
    }

    private var normalizedNote: String? {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedNote.isEmpty ? nil : trimmedNote
    }

    private var shouldShowProjectProgressEditor: Bool {
        linkedItemSelection?.kind == .project
            && linkedItemSelection?.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    @ViewBuilder
    private var projectProgressEditor: some View {
        if shouldShowProjectProgressEditor {
            VStack(alignment: .leading, spacing: 6) {
                Text("Add Progress")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)

                NoteEditorView(text: $projectProgressText, placeholder: "What moved forward?")
                    .frame(minHeight: 72)
                    .accessibilityLabel("Add Progress")
            }
        }
    }

    private func applyLinkedItemSelection(_ selection: LinkedTimeBlockItemSelection) {
        applyLinkedTitleIfNeeded(selection.title)

        if let suggestedCategory = selection.suggestedLifeCategory(in: categories) {
            selectedCategory = suggestedCategory
        }
    }

    private func applyLinkedTitleIfNeeded(_ linkedTitle: String) {
        let currentTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)

        guard currentTitle.isEmpty || currentTitle == lastAutoFilledLinkedTitle else {
            return
        }

        title = linkedTitle
        lastAutoFilledLinkedTitle = linkedTitle
    }

    private var durationText: String {
        guard isValidTimeRange else {
            return "0m"
        }

        let totalMinutes = max(1, Int((endTime.timeIntervalSince(startTime) / 60).rounded()))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours == 0 {
            return "\(minutes)m"
        }

        if minutes == 0 {
            return "\(hours)h"
        }

        return "\(hours)h \(minutes)m"
    }
}

private extension LinkedTimeBlockItemKind {
    var symbolName: String {
        switch self {
        case .due:
            "checkmark.circle"
        case .project:
            "folder"
        case .flower:
            "camera.macro"
        case .growth:
            "leaf"
        }
    }

    var tintColor: Color {
        switch self {
        case .due:
            .orange
        case .project:
            .purple
        case .flower:
            .pink
        case .growth:
            .green
        }
    }
}
