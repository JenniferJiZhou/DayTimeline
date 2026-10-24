import Foundation
import SwiftData
import SwiftUI

struct CustomTimelinePlaceholderView: View {
    let store: CalendarStore
    @State private var selectedDetailItem: SelectedTimelineItem?
    @State private var pendingEditItem: SelectedTimelineItem?
    @State private var selectedDeadlineDetail: DeadlineItem?
    @State private var pendingEditDeadline: DeadlineItem?
    @State private var selectedDeadlineEditor: DeadlineItem?
    @State private var editingTinyTask: TinyTaskEditTarget?
    @State private var duplicatingTinyTask: TinyTaskEditTarget?
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var personalTaskItems: [PersistedPersonalTaskItem]

    var selectionMode: CustomSelectionMode
    var selectedDates: Set<Date>
    var selectedWeekStarts: Set<Date>
    var onEditDates: () -> Void
    var onSelectItem: (SelectedTimelineItem) -> Void
    var onCreateEntry: (TimelineAddRequest) -> Void

    private let calendar = Calendar.current

    var body: some View {
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        VStack(spacing: 0) {
            header

            Divider()

            content
        }
        .sheet(
            item: $selectedDetailItem,
            onDismiss: openPendingEditor
        ) { item in
            NavigationStack {
                TimelineItemDetailView(
                    store: store,
                    item: item,
                    onEdit: {
                        pendingEditItem = item
                        selectedDetailItem = nil
                    }
                )
            }
        }
        .sheet(
            item: $selectedDeadlineDetail,
            onDismiss: openPendingDeadlineEditor
        ) { deadline in
            NavigationStack {
                DeadlineDetailView(
                    store: store,
                    deadline: deadline,
                    onEdit: {
                        pendingEditDeadline = deadline
                        selectedDeadlineDetail = nil
                    }
                )
            }
        }
        .sheet(item: $selectedDeadlineEditor) { deadline in
            NavigationStack {
                deadlineEditView(for: deadline)
            }
        }
        .sheet(item: $editingTinyTask) { editTarget in
            NavigationStack {
                TinyTaskEditSheet(
                    title: "Edit Memo",
                    initialTitle: editTarget.title,
                    initialTargetDate: editTarget.targetDate,
                    initialRangeStartDate: editTarget.rangeStartDate,
                    initialRangeStartTime: editTarget.rangeStartTime,
                    initialTargetTime: editTarget.targetTime,
                    initialRemindAt: editTarget.remindAt,
                    initialIsHighImportance: editTarget.isHighImportance,
                    onCancel: {
                        editingTinyTask = nil
                    },
                    onSave: { title, targetDate, targetTime, remindAt, isHighImportance, rangeStartDate, rangeStartTime in
                        store.updateTinyTask(
                            id: editTarget.id,
                            title: title,
                            targetDate: targetDate,
                            targetTime: targetTime,
                            remindAt: remindAt,
                            isHighImportance: isHighImportance,
                            rangeStartDate: rangeStartDate,
                            rangeStartTime: rangeStartTime
                        )
                        editingTinyTask = nil
                    },
                    onDuplicate: { draft in
                        editingTinyTask = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            duplicatingTinyTask = draft
                        }
                    }
                )
            }
        }
        .sheet(item: $duplicatingTinyTask) { draft in
            TinyTaskDuplicateSheet(
                store: store,
                draft: draft,
                onDismiss: {
                    duplicatingTinyTask = nil
                }
            )
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Custom View")
                    .font(AppTypography.text(.title2, weight: .semibold))

                Text(selectionMode.rawValue)
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)

                Text(selectionSummary)
                    .font(AppTypography.text(.subheadline, weight: .medium))
            }

            Spacer()

            Button("Edit Dates", action: onEditDates)
                .calendarProminentButtonStyle()
        }
        .padding()
    }

    @ViewBuilder
    private var content: some View {
        switch selectionMode {
        case .dates:
            if sortedSelectedDates.isEmpty {
                ContentUnavailableView(
                    "No custom dates selected yet",
                    systemImage: "calendar.badge.plus",
                    description: Text("Choose dates to compare specific days.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                CustomDateTimelineOverview(
                    days: customTimelineDays,
                    calendar: calendar,
                    memoTasks: store.tinyTasks,
                    personalTaskItems: personalTaskItems,
                    lifeCategories: store.categories,
                    onSelectItem: onSelectItem,
                    onToggleDeadlineCompletion: { deadline in
                        store.toggleDeadlineCompletion(deadline)
                    },
                    onSelectDeadline: { deadline in
                        selectedDeadlineDetail = deadline
                    },
                    onToggleMemoCompletion: { task in
                        store.toggleTinyTaskCompleted(id: task.id)
                    },
                    onEditMemo: { task in
                        editingTinyTask = TinyTaskEditTarget(task: task)
                    },
                    onDeleteMemo: { task in
                        store.deleteTinyTask(id: task.id)
                    },
                    onCreateEntry: onCreateEntry
                )
            }

        case .weeks:
            if sortedSelectedWeekStarts.isEmpty {
                ContentUnavailableView(
                    "No custom weeks selected yet",
                    systemImage: "calendar.badge.plus",
                    description: Text("Choose weeks to compare weekly patterns.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                CustomWeekComparisonView(
                    store: store,
                    weekStarts: sortedSelectedWeekStarts,
                    calendar: calendar,
                    onSelectItem: { item in
                        selectedDetailItem = item
                    }
                )
            }
        }
    }

    private var sortedSelectedDates: [Date] {
        Set(selectedDates.map { calendar.startOfDay(for: $0) }).sorted()
    }

    private var customTimelineDays: [CustomTimelineDay] {
        sortedSelectedDates.map { date in
            CustomTimelineDay(
                date: date,
                allDayEvents: allDayOccurrences(for: date),
                items: timelineItems(for: date),
                deadlines: store.deadlines(overlapping: date, calendar: calendar)
            )
        }
    }

    private var sortedSelectedWeekStarts: [Date] {
        Set(selectedWeekStarts.map { date in
            let weekStart = calendar.dateInterval(of: .weekOfYear, for: date)?.start
                ?? date
            return calendar.startOfDay(for: weekStart)
        })
        .sorted()
    }

    private var selectionSummary: String {
        switch selectionMode {
        case .dates:
            "\(sortedSelectedDates.count) / \(selectionMode.maximumSelectionCount) days selected"
        case .weeks:
            "\(sortedSelectedWeekStarts.count) / \(selectionMode.maximumSelectionCount) weeks selected"
        }
    }

    private func timelineItems(for date: Date) -> [TimelineDisplayItem] {
        let scheduledItems = store.timedScheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar).map { occurrence in
            let event = occurrence.event
            return TimelineDisplayItem(
                id: occurrence.id,
                sourceID: event.id,
                kind: .scheduledEvent,
                title: event.title,
                category: event.category,
                startTime: occurrence.occurrenceStartTime,
                endTime: occurrence.occurrenceEndTime,
                locationName: event.locationName,
                linkedKind: LinkedTimeBlockItemKind(rawValue: event.linkedTaskKindRaw ?? ""),
                linkedTaskId: event.linkedTaskId,
                linkedTaskTitleSnapshot: event.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: event.linkedTaskCategoryNameSnapshot
            )
        }
        let actualItems = store.actualSessions(on: date, calendar: calendar).map { session in
            TimelineDisplayItem(
                id: "actual-\(session.id.uuidString)",
                sourceID: session.id,
                kind: .actualSession,
                title: session.title,
                category: session.category,
                startTime: session.startTime,
                endTime: session.endTime,
                locationName: session.locationName,
                linkedKind: LinkedTimeBlockItemKind(rawValue: session.linkedTaskKindRaw ?? ""),
                linkedTaskId: session.linkedTaskId,
                linkedTaskTitleSnapshot: session.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: session.linkedTaskCategoryNameSnapshot,
                offTask: session.offTask
            )
        }

        return (scheduledItems + actualItems).sorted {
            if $0.startTime == $1.startTime {
                return $0.endTime < $1.endTime
            }

            return $0.startTime < $1.startTime
        }
    }

    private func allDayOccurrences(for date: Date) -> [ScheduledEventOccurrence] {
        store.allDayScheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar)
    }

    private func openPendingEditor() {
        guard let item = pendingEditItem else {
            return
        }

        pendingEditItem = nil
        DispatchQueue.main.async {
            onSelectItem(item)
        }
    }

    private func openPendingDeadlineEditor() {
        guard let deadline = pendingEditDeadline else {
            return
        }

        pendingEditDeadline = nil
        DispatchQueue.main.async {
            selectedDeadlineEditor = deadline
        }
    }

    @ViewBuilder
    private func deadlineEditView(for deadline: DeadlineItem) -> some View {
        if let currentDeadline = store.deadline(id: deadline.id) {
            EditDeadlineView(
                store: store,
                deadline: currentDeadline,
                occurrenceDueDate: deadline.dueDate
            )
        } else {
            MissingDeadlineView()
        }
    }
}

private struct CustomTimelineDay: Identifiable {
    var date: Date
    var allDayEvents: [ScheduledEventOccurrence]
    var items: [TimelineDisplayItem]
    var deadlines: [DeadlineItem]

    var id: Date {
        date
    }
}

private struct CustomDateTimelineOverview: View {
    var days: [CustomTimelineDay]
    var calendar: Calendar
    var memoTasks: [PersistedTinyTaskItem]
    var personalTaskItems: [PersistedPersonalTaskItem]
    var lifeCategories: [LifeCategory]
    var onSelectItem: (SelectedTimelineItem) -> Void
    var onToggleDeadlineCompletion: (DeadlineItem) -> Void
    var onSelectDeadline: (DeadlineItem) -> Void
    var onToggleMemoCompletion: (PersistedTinyTaskItem) -> Void
    var onEditMemo: (PersistedTinyTaskItem) -> Void
    var onDeleteMemo: (PersistedTinyTaskItem) -> Void
    var onCreateEntry: (TimelineAddRequest) -> Void
    @State private var expandedDeadlineDays: Set<Date> = []
    @State private var expandedFinishedDeadlineDays: Set<Date> = []
    @State private var hiddenDeadlineDays: Set<Date> = []
    @State private var expandedMemoDays: Set<Date> = []
    @State private var dragSelection: TimelineDragSelection?

    private let hourHeight: CGFloat = 56
    private let hourLabelWidth: CGFloat = 56
    private let minimumColumnWidth: CGFloat = 96
    private let dayTitleHeaderHeight: CGFloat = 52
    private let allDayRowHeight: CGFloat = 22
    private let allDayRowSpacing: CGFloat = 3
    private let allDayVerticalPadding: CGFloat = 5
    private let highImportanceRowHeight: CGFloat = 20
    private let highImportanceRowSpacing: CGFloat = 3
    private let highImportanceVerticalPadding: CGFloat = 5
    private let maxVisibleHighImportanceMemos = 3
    private let maxVisibleIncompleteDeadlines = 3
    private let deadlineRowHeight: CGFloat = 20
    private let deadlineRowSpacing: CGFloat = 3
    private let deadlineVerticalPadding: CGFloat = 6
    private let maxVisibleMemos = 3
    private let memoRowHeight: CGFloat = 17
    private let memoRowSpacing: CGFloat = 3
    private let memoVerticalPadding: CGFloat = 5
    private let blockHorizontalPadding: CGFloat = 6
    private let blockColumnSpacing: CGFloat = 4

    private var totalHeight: CGFloat {
        24 * hourHeight
    }

    private var dayHeaderHeight: CGFloat {
        dayTitleHeaderHeight
            + highImportanceHeaderHeight
            + allDayHeaderHeight
            + deadlineHeaderHeight
            + memoHeaderHeight
    }

    private var highImportanceHeaderHeight: CGFloat {
        let rowCount = maxHighImportanceHeaderRowCount
        guard rowCount > 0 else {
            return 0
        }

        return CGFloat(rowCount) * highImportanceRowHeight
            + CGFloat(max(rowCount - 1, 0)) * highImportanceRowSpacing
            + highImportanceVerticalPadding * 2
    }

    private var allDayHeaderHeight: CGFloat {
        let rowCount = maxAllDayHeaderRowCount
        guard rowCount > 0 else {
            return 0
        }

        return CGFloat(rowCount) * allDayRowHeight
            + CGFloat(max(rowCount - 1, 0)) * allDayRowSpacing
            + allDayVerticalPadding * 2
    }

    private var deadlineHeaderHeight: CGFloat {
        let rowCount = maxDeadlineHeaderRowCount
        guard rowCount > 0 else {
            return 0
        }

        return CGFloat(rowCount) * deadlineRowHeight
            + CGFloat(max(rowCount - 1, 0)) * deadlineRowSpacing
            + deadlineVerticalPadding * 2
    }

    private var memoHeaderHeight: CGFloat {
        let rowCount = maxMemoHeaderRowCount
        guard rowCount > 0 else {
            return 0
        }

        return CGFloat(rowCount) * memoRowHeight
            + CGFloat(max(rowCount - 1, 0)) * memoRowSpacing
            + memoVerticalPadding * 2
    }

    private var maxDeadlineHeaderRowCount: Int {
        days.map(deadlineDisplayRowCount).max() ?? 0
    }

    private var maxHighImportanceHeaderRowCount: Int {
        days.map(highImportanceDisplayRowCount).max() ?? 0
    }

    private var maxMemoHeaderRowCount: Int {
        days.map(memoDisplayRowCount).max() ?? 0
    }

    private var maxAllDayHeaderRowCount: Int {
        days.map(\.allDayEvents.count).max() ?? 0
    }

    private var layoutScale: CGFloat {
        hourHeight / TimelineLayout.hourHeight
    }

    var body: some View {
        GeometryReader { proxy in
            let dayColumnWidth = adaptiveColumnWidth(for: proxy.size.width)

            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: 0) {
                    hourLabelColumn

                    HStack(alignment: .top, spacing: 0) {
                        ForEach(days) { day in
                            dayColumn(day, width: dayColumnWidth)
                        }
                    }
                }
                .padding(.trailing)
            }
            .scrollIndicators(.visible)
        }
    }

    private var hourLabelColumn: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(width: hourLabelWidth, height: dayHeaderHeight)

            ZStack(alignment: .topTrailing) {
                ForEach(0...24, id: \.self) { hour in
                    Text(DateFormatting.hourLabel(hour))
                        .font(AppTypography.number(.caption2))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .padding(.trailing, 6)
                        .offset(y: CGFloat(hour) * hourHeight - 6)
                }
            }
            .frame(width: hourLabelWidth, height: totalHeight, alignment: .topTrailing)
        }
    }

    private func dayColumn(_ day: CustomTimelineDay, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            dayHeader(for: day.date, width: width)

            ZStack(alignment: .topLeading) {
                blankTimelineTapLayer(for: day.date, width: width)

                hourGuideLines(width: width)
                    .allowsHitTesting(false)

                dragSelectionPreview(for: day.date, width: width)
                    .allowsHitTesting(false)

                timelineBlocks(for: day, dayColumnWidth: width)
            }
            .frame(width: width, height: totalHeight, alignment: .topLeading)
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(.quaternary)
                    .frame(width: 1)
            }
        }
    }

    private func dayHeader(for date: Date, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                HStack(spacing: 5) {
                    Text(date.formatted(.dateTime.weekday(.abbreviated)))
                        .font(AppTypography.text(.caption, weight: .semibold))

                    if calendar.isDateInToday(date) {
                        Text("Today")
                            .font(AppTypography.text(.caption2, weight: .semibold))
                            .foregroundStyle(.blue)
                    }
                }

                Text(date.formatted(.dateTime.month(.abbreviated).day().year()))
                    .font(AppTypography.text(.caption2))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: width, height: dayTitleHeaderHeight)

            if highImportanceHeaderHeight > 0 {
                highImportanceHeaderRows(for: date)
                    .frame(width: width, height: highImportanceHeaderHeight, alignment: .topLeading)
            }

            if allDayHeaderHeight > 0 {
                allDayHeaderRows(for: date)
                    .frame(width: width, height: allDayHeaderHeight, alignment: .topLeading)
            }

            if deadlineHeaderHeight > 0 {
                deadlineHeaderRows(for: date)
                    .frame(width: width, height: deadlineHeaderHeight, alignment: .topLeading)
            }

            if memoHeaderHeight > 0 {
                memoHeaderRows(for: date)
                    .frame(width: width, height: memoHeaderHeight, alignment: .topLeading)
            }
        }
        .frame(width: width, height: dayHeaderHeight, alignment: .top)
        .background(.thinMaterial)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(.quaternary)
                .frame(height: 1)
        }
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(.quaternary)
                .frame(width: 1)
        }
    }

    private func allDayHeaderRows(for date: Date) -> some View {
        VStack(alignment: .leading, spacing: allDayRowSpacing) {
            ForEach(allDayEvents(for: date)) { occurrence in
                AllDayScheduledEventRowView(
                    title: occurrence.event.title,
                    category: occurrence.event.category,
                    onTap: {
                        onSelectItem(
                            .scheduledEvent(
                                occurrence.event.id,
                                occurrence: ScheduledOccurrenceContext(
                                    startTime: occurrence.occurrenceStartTime,
                                    endTime: occurrence.occurrenceEndTime
                                )
                            )
                        )
                    }
                )
                .frame(height: allDayRowHeight)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, allDayVerticalPadding)
    }

    private func highImportanceHeaderRows(for date: Date) -> some View {
        let memos = highImportanceMemos(for: date)
        let visibleMemos = Array(memos.prefix(maxVisibleHighImportanceMemos))
        let hiddenCount = max(0, memos.count - visibleMemos.count)

        return VStack(alignment: .leading, spacing: highImportanceRowSpacing) {
            ForEach(visibleMemos, id: \.id) { memo in
                HighImportanceMemoChipView(
                    memo: memo,
                    isCompact: true,
                    onToggle: {
                        onToggleMemoCompletion(memo)
                    },
                    onEdit: {
                        onEditMemo(memo)
                    },
                    onDelete: {
                        onDeleteMemo(memo)
                    }
                )
                .frame(height: highImportanceRowHeight, alignment: .leading)
            }

            if hiddenCount > 0 {
                Text("+\(hiddenCount) more")
                    .font(AppTypography.text(.caption2, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 18)
                    .frame(height: highImportanceRowHeight, alignment: .leading)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, highImportanceVerticalPadding)
    }

    private func deadlineHeaderRows(for date: Date) -> some View {
        let deadlines = deadlines(for: date)

        return VStack(alignment: .leading, spacing: deadlineRowSpacing) {
            if !deadlines.isEmpty {
                Button {
                    toggleDeadlineVisibility(for: date)
                } label: {
                    HStack(spacing: 4) {
                        Text("DDL · \(deadlines.count)")
                            .font(AppTypography.text(.caption2, weight: .semibold))

                        Image(
                            systemName: isDeadlineSectionHidden(for: date)
                                ? "chevron.right"
                                : "chevron.down"
                        )
                        .font(AppTypography.text(.caption2, weight: .semibold))
                        .foregroundStyle(.secondary)

                        Spacer(minLength: 0)
                    }
                    .frame(height: deadlineRowHeight, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !isDeadlineSectionHidden(for: date) {
                    CompactDeadlineListView(
                        deadlines: deadlines,
                        maxVisibleIncomplete: maxVisibleIncompleteDeadlines,
                        showsMetadata: false,
                        rowHeight: deadlineRowHeight,
                        isShowingAllIncomplete: expandedIncompleteBinding(for: date),
                        isShowingFinished: expandedFinishedBinding(for: date),
                        onToggleCompletion: onToggleDeadlineCompletion,
                        onEdit: onSelectDeadline
                    )
                }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, deadlineVerticalPadding)
    }

    private func memoHeaderRows(for date: Date) -> some View {
        let memos = memos(for: date)
        let visibleMemos = visibleMemos(for: date)
        let hiddenCount = max(0, memos.count - visibleMemos.count)

        return VStack(alignment: .leading, spacing: memoRowSpacing) {
            ForEach(visibleMemos, id: \.id) { memo in
                CustomDateMemoRow(
                    memo: memo,
                    onToggle: {
                        onToggleMemoCompletion(memo)
                    },
                    onEdit: {
                        onEditMemo(memo)
                    },
                    onDelete: {
                        onDeleteMemo(memo)
                    }
                )
                .frame(height: memoRowHeight)
            }

            if hiddenCount > 0 {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        _ = expandedMemoDays.insert(normalizedDayKey(for: date))
                    }
                } label: {
                    Text("+\(hiddenCount) more")
                        .font(AppTypography.text(.caption2, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.leading, 17)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: memoRowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, memoVerticalPadding)
    }

    private func deadlineDisplayRowCount(for day: CustomTimelineDay) -> Int {
        guard !day.deadlines.isEmpty else {
            return 0
        }

        let incompleteCount = day.deadlines.filter { !$0.isCompleted }.count
        let completedCount = day.deadlines.filter(\.isCompleted).count
        let dayKey = normalizedDayKey(for: day.date)
        let isShowingAllIncomplete = expandedDeadlineDays.contains(dayKey)
        let isShowingFinished = expandedFinishedDeadlineDays.contains(dayKey)
        let isHidden = hiddenDeadlineDays.contains(dayKey)

        guard !isHidden else {
            return 1
        }

        var rowCount = 1
        rowCount += isShowingAllIncomplete
            ? incompleteCount
            : min(incompleteCount, maxVisibleIncompleteDeadlines)

        if incompleteCount > maxVisibleIncompleteDeadlines {
            rowCount += 1
        }

        if completedCount > 0 {
            rowCount += 1

            if isShowingFinished {
                rowCount += completedCount + 1
            }
        }

        return rowCount
    }

    private func memoDisplayRowCount(for day: CustomTimelineDay) -> Int {
        let memos = memos(for: day.date)
        guard !memos.isEmpty else {
            return 0
        }

        let visibleCount = visibleMemos(for: day.date).count
        let hiddenCount = max(0, memos.count - visibleCount)
        return visibleCount + (hiddenCount > 0 ? 1 : 0)
    }

    private func highImportanceDisplayRowCount(for day: CustomTimelineDay) -> Int {
        let memos = highImportanceMemos(for: day.date)
        guard !memos.isEmpty else {
            return 0
        }

        let visibleCount = min(memos.count, maxVisibleHighImportanceMemos)
        return visibleCount + (memos.count > maxVisibleHighImportanceMemos ? 1 : 0)
    }

    private func deadlines(for date: Date) -> [DeadlineItem] {
        let dayKey = normalizedDayKey(for: date)
        return days.first { normalizedDayKey(for: $0.date) == dayKey }?.deadlines ?? []
    }

    private func memos(for date: Date) -> [PersistedTinyTaskItem] {
        TinyTaskPresentation.dailyVisibleTasks(
            from: memoTasks,
            for: date,
            pendingHideIDs: [],
            calendar: calendar,
            allowNoDateOnPastDays: false
        )
    }

    private func highImportanceMemos(for date: Date) -> [PersistedTinyTaskItem] {
        TinyTaskPresentation.highImportanceTasks(
            from: memoTasks,
            for: date,
            calendar: calendar,
            allowNoDateOnPastDays: false
        )
    }

    private func visibleMemos(for date: Date) -> [PersistedTinyTaskItem] {
        let memos = memos(for: date)
        guard !expandedMemoDays.contains(normalizedDayKey(for: date)) else {
            return memos
        }

        return Array(memos.prefix(maxVisibleMemos))
    }

    private func allDayEvents(for date: Date) -> [ScheduledEventOccurrence] {
        let dayKey = normalizedDayKey(for: date)
        return days.first { normalizedDayKey(for: $0.date) == dayKey }?.allDayEvents ?? []
    }

    private func isDeadlineSectionHidden(for date: Date) -> Bool {
        hiddenDeadlineDays.contains(normalizedDayKey(for: date))
    }

    private func toggleDeadlineVisibility(for date: Date) {
        let dayKey = normalizedDayKey(for: date)
        if hiddenDeadlineDays.contains(dayKey) {
            hiddenDeadlineDays.remove(dayKey)
        } else {
            hiddenDeadlineDays.insert(dayKey)
        }
    }

    private func expandedIncompleteBinding(for date: Date) -> Binding<Bool> {
        let dayKey = normalizedDayKey(for: date)
        return Binding {
            expandedDeadlineDays.contains(dayKey)
        } set: { isExpanded in
            if isExpanded {
                expandedDeadlineDays.insert(dayKey)
            } else {
                expandedDeadlineDays.remove(dayKey)
            }
        }
    }

    private func expandedFinishedBinding(for date: Date) -> Binding<Bool> {
        let dayKey = normalizedDayKey(for: date)
        return Binding {
            expandedFinishedDeadlineDays.contains(dayKey)
        } set: { isExpanded in
            if isExpanded {
                expandedFinishedDeadlineDays.insert(dayKey)
            } else {
                expandedFinishedDeadlineDays.remove(dayKey)
            }
        }
    }

    private func normalizedDayKey(for date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    private func hourGuideLines(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0...24, id: \.self) { hour in
                Rectangle()
                    .fill(Color.secondary.opacity(hour == 0 || hour == 24 ? 0.3 : 0.12))
                    .frame(
                        width: width,
                        height: hour == 0 || hour == 24 ? 1 : 0.5
                    )
                    .offset(y: CGFloat(hour) * hourHeight)
            }
        }
    }

    @ViewBuilder
    private func timelineBlocks(
        for day: CustomTimelineDay,
        dayColumnWidth: CGFloat
    ) -> some View {
        if let dayInterval = calendar.dateInterval(of: .day, for: day.date) {
            let layoutItems = TimelineOverlapLayout.layoutItems(
                for: day.items,
                on: day.date,
                calendar: calendar
            )

            ForEach(layoutItems) { layoutItem in
                let blockWidth = blockWidth(
                    for: layoutItem,
                    dayColumnWidth: dayColumnWidth
                )
                let xOffset = blockXOffset(for: layoutItem, width: blockWidth)
                let visibleStart = max(layoutItem.displayItem.startTime, dayInterval.start)
                let visibleEnd = min(layoutItem.displayItem.endTime, dayInterval.end)
                let blockHeight = max(layoutItem.height * layoutScale, 24)

                CustomDateTimelineBlock(
                    item: layoutItem.displayItem,
                    visibleStart: visibleStart,
                    visibleEnd: visibleEnd,
                    availableHeight: blockHeight,
                    showsLinkedKindBadge: layoutItem.height * layoutScale >= 54,
                    linkedDisplayMetadata: linkedDisplayMetadata(for: layoutItem.displayItem),
                    onTap: {
                        onSelectItem(selection(for: layoutItem.displayItem))
                    }
                )
                .frame(
                    width: blockWidth,
                    height: blockHeight,
                    alignment: .topLeading
                )
                .offset(
                    x: xOffset,
                    y: layoutItem.y * layoutScale
                )
            }
        }
    }

    private func blockWidth(
        for layoutItem: TimelineLayoutItem,
        dayColumnWidth: CGFloat
    ) -> CGFloat {
        let columnCount = max(layoutItem.columnCount, 1)
        let availableWidth = dayColumnWidth - blockHorizontalPadding * 2
        let totalSpacing = blockColumnSpacing * CGFloat(columnCount - 1)
        return max(1, (availableWidth - totalSpacing) / CGFloat(columnCount))
    }

    private func blockXOffset(
        for layoutItem: TimelineLayoutItem,
        width: CGFloat
    ) -> CGFloat {
        blockHorizontalPadding
            + CGFloat(layoutItem.column) * (width + blockColumnSpacing)
    }

    private func selection(for item: TimelineDisplayItem) -> SelectedTimelineItem {
        switch item.kind {
        case .scheduledEvent:
            .scheduledEvent(
                item.sourceID,
                occurrence: ScheduledOccurrenceContext(
                    startTime: item.startTime,
                    endTime: item.endTime
                )
            )
        case .actualSession:
            .actualSession(item.sourceID)
        case .runningTimer:
            .actualSession(item.sourceID)
        }
    }

    private func linkedDisplayMetadata(for item: TimelineDisplayItem) -> LinkedTaskDisplayMetadata? {
        LinkedTaskDisplayResolver.metadata(
            kind: item.linkedKind,
            id: item.linkedTaskId,
            titleSnapshot: item.linkedTaskTitleSnapshot,
            categoryNameSnapshot: item.linkedTaskCategoryNameSnapshot,
            personalTaskItems: personalTaskItems,
            lifeCategories: lifeCategories,
            fallbackCategory: item.category
        )
    }

    private func adaptiveColumnWidth(for viewportWidth: CGFloat) -> CGFloat {
        let availableWidth = max(viewportWidth - hourLabelWidth, 0)
        guard !days.isEmpty, availableWidth > 0 else {
            return minimumColumnWidth
        }

        let proposedWidth = availableWidth / CGFloat(days.count)
        return max(minimumColumnWidth, proposedWidth)
    }

    private func blankTimelineTapLayer(for date: Date, width: CGFloat) -> some View {
        let layer = Rectangle()
            .fill(Color.clear)
            .frame(width: width, height: totalHeight)
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        handleBlankTimelineTap(at: value.location.y, on: date)
                    }
            )
            .accessibilityLabel("Add time block")

        #if os(macOS)
        return layer.simultaneousGesture(timelineDragGesture(for: date))
        #else
        return layer
        #endif
    }

    private func handleBlankTimelineTap(at yPosition: CGFloat, on date: Date) {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return
        }

        let clampedY = min(max(yPosition, 0), totalHeight)
        let rawMinutes = clampedY / hourHeight * 60
        let snappedMinutes = Int((rawMinutes / 15).rounded()) * 15
        let clampedMinutes = min(max(snappedMinutes, 0), 24 * 60 - 15)
        let startTime = calendar.date(
            byAdding: .minute,
            value: clampedMinutes,
            to: dayInterval.start
        ) ?? dayInterval.start
        let proposedEndTime = calendar.date(byAdding: .hour, value: 1, to: startTime)
            ?? startTime
        let endTime = min(proposedEndTime, dayInterval.end)

        guard endTime > startTime else {
            return
        }

        onCreateEntry(
            TimelineAddRequest(
                kind: .forStartTime(startTime),
                startTime: startTime,
                endTime: endTime
            )
        )
    }

    @ViewBuilder
    private func dragSelectionPreview(for date: Date, width: CGFloat) -> some View {
        if let dragSelection,
           calendar.isDate(dragSelection.day, inSameDayAs: date) {
            TimelineDragSelectionPreview(
                selection: dragSelection,
                width: max(width - blockHorizontalPadding * 2, 1),
                hourHeight: hourHeight,
                calendar: calendar
            )
            .offset(x: blockHorizontalPadding)
        }
    }

    #if os(macOS)
    private func timelineDragGesture(for date: Date) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                dragSelection = TimelineDragSelection(
                    day: date,
                    startY: value.startLocation.y,
                    currentY: value.location.y,
                    hourHeight: hourHeight,
                    calendar: calendar
                )
            }
            .onEnded { value in
                let selection = TimelineDragSelection(
                    day: date,
                    startY: value.startLocation.y,
                    currentY: value.location.y,
                    hourHeight: hourHeight,
                    calendar: calendar
                )
                dragSelection = nil

                guard let selection else {
                    return
                }

                onCreateEntry(
                    TimelineAddRequest(
                        kind: .forStartTime(selection.startTime(calendar: calendar)),
                        startTime: selection.startTime(calendar: calendar),
                        endTime: selection.endTime(calendar: calendar)
                    )
                )
            }
    }
    #endif
}

private struct CustomDateTimelineBlock: View {
    var item: TimelineDisplayItem
    var visibleStart: Date
    var visibleEnd: Date
    var availableHeight: CGFloat
    var showsLinkedKindBadge: Bool
    var linkedDisplayMetadata: LinkedTaskDisplayMetadata?
    var onTap: () -> Void

    @AppStorage(CustomAppearancePreferences.sessionSurfaceStyleKey)
    private var sessionSurfaceStyleRawValue = SessionSurfaceStyle.clean.rawValue
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    private var categoryColor: Color {
        (linkedDisplayMetadata?.isProject == true ? linkedDisplayMetadata?.projectPrimaryTintColor : nil)
            ?? CategoryColor.color(
                for: item.category.colorName,
                background: selectedBackgroundChoice,
                systemColorScheme: systemColorScheme
            )
    }

    private var categoryRGB: RGBColor? {
        (linkedDisplayMetadata?.isProject == true
            ? linkedDisplayMetadata?.projectPrimaryTintRGB
            : nil)
            ?? CategoryColor.rgb(
                for: item.category.colorName,
                background: selectedBackgroundChoice,
                systemColorScheme: systemColorScheme
            )
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(categoryColor.opacity(0.95))
                    .frame(width: 7)

                VStack(alignment: .leading, spacing: 2) {
                    Text(CategoryNameFormatting.title(item.title, categoryName: item.category.name))
                        .font(AppTypography.text(.caption, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(DateFormatting.sessionTimeRange(from: item.startTime, to: item.endTime, calendar: calendar, locale: locale))
                        .font(AppTypography.number(.caption2))
                        .monospacedDigit()
                        .lineLimit(availableHeight >= 76 ? 4 : 2)
                        .truncationMode(.tail)

                    Text(kindTitle)
                        .font(AppTypography.text(.caption2, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if showsLinkedKindBadge, let linkedDisplayMetadata {
                        Label(linkedDisplayMetadata.kindLabel, systemImage: linkedDisplayMetadata.symbolName)
                            .font(AppTypography.text(.caption2, weight: .medium))
                            .foregroundStyle(linkedDisplayMetadata.tintColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else if showsLinkedKindBadge, let linkedKind = item.linkedKind {
                        Label(linkedKind.linkDisplayLabel, systemImage: "link")
                            .font(AppTypography.text(.caption2, weight: .medium))
                            .foregroundStyle(.secondary.opacity(0.82))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(surface.foregroundColor)
            .background(surface)
            .overlay {
                if item.kind == .scheduledEvent {
                    ScheduledSessionOutlineShape(leadingInset: 7, cornerRadius: 7)
                        .stroke(
                            categoryColor.opacity(
                                selectedSessionSurfaceStyle == .ember ? 0.58 : 0.9
                            ),
                            style: StrokeStyle(lineWidth: 1, dash: [5, 3])
                        )
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .accessibilityHint("Opens the item editor")
    }

    private var kindTitle: String {
        switch item.kind {
        case .scheduledEvent:
            "Scheduled"
        case .actualSession:
            "Actual"
        case .runningTimer:
            "Running"
        }
    }

    private var selectedSessionSurfaceStyle: SessionSurfaceStyle {
        SessionSurfaceStyle.resolved(rawValue: sessionSurfaceStyleRawValue)
    }

    private var selectedBackgroundChoice: AppBackgroundChoice {
        AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue)
    }

    private var surface: SessionBlockSurface {
        SessionBlockSurface(
            categoryColor: categoryColor,
            categoryRGB: categoryRGB,
            state: item.kind == .scheduledEvent ? .planned : .actual,
            style: selectedSessionSurfaceStyle,
            background: selectedBackgroundChoice,
            stableIdentifier: item.id,
            height: availableHeight,
            cornerRadius: 7,
            offTaskBands: item.offTask?.bands(sessionStart: item.startTime, sessionEnd: item.endTime,
                visibleStart: visibleStart, visibleEnd: visibleEnd) ?? []
        )
    }
}

private struct CustomDateMemoRow: View {
    let memo: PersistedTinyTaskItem
    var onToggle: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void

    private var urgency: TinyTaskUrgency {
        TinyTaskPresentation.urgency(for: memo)
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onToggle) {
                Image(systemName: memo.completedAt == nil ? "circle" : "checkmark.circle.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(urgency.controlColor)
                    .frame(width: 12, height: 12)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(memo.completedAt == nil ? "Mark memo complete" : "Mark memo incomplete")

            Button(action: onEdit) {
                Text(TinyTaskPresentation.displayTitle(for: memo))
                    .font(AppTypography.text(.caption2))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(urgency.textColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}
