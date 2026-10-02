import Foundation
import SwiftUI

struct CustomWeekComparisonView: View {
    @ObservedObject var store: CalendarStore
    @State private var selectedDeadlineDetail: DeadlineItem?
    @State private var pendingEditDeadline: DeadlineItem?
    @State private var selectedDeadlineEditor: DeadlineItem?
    @State private var editingTinyTask: TinyTaskEditTarget?
    @State private var duplicatingTinyTask: TinyTaskEditTarget?
    @State private var expandedMemoDays: Set<Date> = []

    var weekStarts: [Date]
    var calendar: Calendar
    var onSelectItem: (SelectedTimelineItem) -> Void

    private let rowHeaderWidth: CGFloat = 64
    private let minimumDayCellWidth: CGFloat = 88
    private let weekdayHeaderHeight: CGFloat = 32
    private let minimumWeekRowHeight: CGFloat = 84
    private let maximumWeekRowHeight: CGFloat = 240
    private let tablePadding: CGFloat = 16
    private let maxVisibleMemos = 3

    var body: some View {
        let _ = BodyEvaluationCounter.tick("CustomWeekComparisonView")
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        GeometryReader { geometry in
            let dayCellWidth = adaptiveDayCellWidth(for: geometry.size.width)
            let weekRowHeight = adaptiveWeekRowHeight(for: geometry.size.height)

            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: 0) {
                    weekdayHeaderRow(dayCellWidth: dayCellWidth)

                    ForEach(sortedWeekStarts, id: \.self) { weekStart in
                        weekRow(
                            startingAt: weekStart,
                            dayCellWidth: dayCellWidth,
                            rowHeight: weekRowHeight
                        )
                    }
                }
                .overlay {
                    Rectangle()
                        .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
                }
                .padding(tablePadding)
            }
            .scrollIndicators(.visible)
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

    private var sortedWeekStarts: [Date] {
        Set(weekStarts.map { date in
            let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start
                ?? date
            return calendar.startOfDay(for: start)
        })
        .sorted()
    }

    private func weekdayHeaderRow(dayCellWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text("Week")
                .padding(.leading, 7)
                .frame(width: rowHeaderWidth, alignment: .leading)

            ForEach(0..<7, id: \.self) { dayOffset in
                Text(weekdayLabel(for: dayOffset))
                    .frame(width: dayCellWidth)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(Color.secondary.opacity(0.14))
                            .frame(width: 1)
                    }
            }
        }
        .font(AppTypography.text(.caption, weight: .semibold))
        .foregroundStyle(.secondary)
        .frame(height: weekdayHeaderHeight)
        .background(.thinMaterial)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.secondary.opacity(0.18))
                .frame(height: 1)
        }
    }

    private func weekRow(
        startingAt weekStart: Date,
        dayCellWidth: CGFloat,
        rowHeight: CGFloat
    ) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(weekStart.formatted(.dateTime.month(.abbreviated).day()))
                .font(AppTypography.text(.caption, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.top, 7)
                .padding(.leading, 7)
                .frame(
                    width: rowHeaderWidth,
                    height: rowHeight,
                    alignment: .topLeading
                )
                .accessibilityLabel(
                    weekStart.formatted(.dateTime.month(.wide).day().year())
                )

            ForEach(weekDays(startingAt: weekStart)) { day in
                CustomWeekDayCell(
                    day: day,
                    dateLabel: dayLabel(for: day.date, weekStart: weekStart),
                    calendar: calendar,
                    onSelectItem: onSelectItem,
                    onSelectDeadline: { deadline in
                        selectedDeadlineDetail = deadline
                    },
                    onToggleMemo: { memo in
                        store.toggleTinyTaskCompleted(id: memo.id)
                    },
                    onSelectMemo: { memo in
                        editingTinyTask = TinyTaskEditTarget(task: memo)
                    },
                    onDeleteMemo: { memo in
                        store.deleteTinyTask(id: memo.id)
                    },
                    onExpandMemos: { date in
                        _ = expandedMemoDays.insert(calendar.startOfDay(for: date))
                    }
                )
                .frame(width: dayCellWidth, height: rowHeight)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.secondary.opacity(0.14))
                .frame(height: 1)
        }
    }

    private func adaptiveDayCellWidth(for viewportWidth: CGFloat) -> CGFloat {
        let availableWidth = max(
            viewportWidth - rowHeaderWidth - tablePadding * 2,
            0
        )
        guard availableWidth > 0 else {
            return minimumDayCellWidth
        }

        let proposedWidth = availableWidth / 7
        return max(minimumDayCellWidth, proposedWidth)
    }

    private func adaptiveWeekRowHeight(for viewportHeight: CGFloat) -> CGFloat {
        let availableHeight = max(
            viewportHeight - weekdayHeaderHeight - tablePadding * 2,
            0
        )
        guard !sortedWeekStarts.isEmpty, availableHeight > 0 else {
            return minimumWeekRowHeight
        }

        let proposedHeight = availableHeight / CGFloat(sortedWeekStarts.count)
        return min(
            maximumWeekRowHeight,
            max(minimumWeekRowHeight, proposedHeight)
        )
    }

    private func weekdayLabel(for dayOffset: Int) -> String {
        guard let referenceWeekStart = sortedWeekStarts.first,
              let date = calendar.date(
                  byAdding: .day,
                  value: dayOffset,
                  to: referenceWeekStart
              ) else {
            return ""
        }

        return date.formatted(.dateTime.weekday(.abbreviated))
    }

    private func dayLabel(for date: Date, weekStart: Date) -> String {
        let startsNewMonth = calendar.component(.day, from: date) == 1
        let differsFromWeekStartMonth = calendar.component(.month, from: date)
            != calendar.component(.month, from: weekStart)

        if startsNewMonth || differsFromWeekStartMonth {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }

        return "\(calendar.component(.day, from: date))"
    }

    private func weekDays(startingAt weekStart: Date) -> [CustomWeekDay] {
        (0..<7).compactMap { dayOffset in
            guard let date = calendar.date(
                byAdding: .day,
                value: dayOffset,
                to: weekStart
            ) else {
                return nil
            }

            let normalizedDate = calendar.startOfDay(for: date)
            return CustomWeekDay(
                date: normalizedDate,
                allDayItems: allDayItems(for: normalizedDate),
                items: timelineItems(for: normalizedDate),
                deadlines: deadlines(for: normalizedDate),
                highImportanceMemos: highImportanceMemos(for: normalizedDate),
                memos: visibleMemos(for: normalizedDate),
                hiddenMemoCount: hiddenMemoCount(for: normalizedDate)
            )
        }
    }

    private func memos(for date: Date) -> [PersistedTinyTaskItem] {
        TinyTaskPresentation.dailyVisibleTasks(
            from: store.tinyTasks,
            for: date,
            pendingHideIDs: [],
            calendar: calendar,
            allowNoDateOnPastDays: false
        )
    }

    private func highImportanceMemos(for date: Date) -> [PersistedTinyTaskItem] {
        TinyTaskPresentation.highImportanceTasks(
            from: store.tinyTasks,
            for: date,
            calendar: calendar,
            allowNoDateOnPastDays: false
        )
    }

    private func visibleMemos(for date: Date) -> [PersistedTinyTaskItem] {
        let memos = memos(for: date)
        guard !expandedMemoDays.contains(calendar.startOfDay(for: date)) else {
            return memos
        }

        return Array(memos.prefix(maxVisibleMemos))
    }

    private func hiddenMemoCount(for date: Date) -> Int {
        let memos = memos(for: date)
        guard !expandedMemoDays.contains(calendar.startOfDay(for: date)) else {
            return 0
        }

        return max(0, memos.count - maxVisibleMemos)
    }

    private func deadlines(for date: Date) -> [DeadlineItem] {
        store.deadlines(overlapping: date, calendar: calendar)
            .filter { !$0.isCompleted }
    }

    private func timelineItems(for date: Date) -> [CustomWeekItem] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return []
        }

        let scheduledItems = store.timedScheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar).map { occurrence in
            let event = occurrence.event
            return CustomWeekItem(
                id: occurrence.id,
                selection: .scheduledEvent(
                    event.id,
                    occurrence: ScheduledOccurrenceContext(
                        startTime: occurrence.occurrenceStartTime,
                        endTime: occurrence.occurrenceEndTime
                    )
                ),
                title: event.title,
                category: event.category,
                isAllDay: false,
                visibleStart: max(occurrence.occurrenceStartTime, dayInterval.start),
                visibleEnd: min(occurrence.occurrenceEndTime, dayInterval.end)
            )
        }
        let actualItems = store.actualSessions(on: date, calendar: calendar).map { session in
            CustomWeekItem(
                id: "actual-\(session.id)",
                selection: .actualSession(session.id),
                title: session.title,
                category: session.category,
                isAllDay: false,
                visibleStart: max(session.startTime, dayInterval.start),
                visibleEnd: min(session.endTime, dayInterval.end)
            )
        }

        return (scheduledItems + actualItems).sorted {
            if $0.visibleStart == $1.visibleStart {
                return $0.visibleEnd < $1.visibleEnd
            }

            return $0.visibleStart < $1.visibleStart
        }
    }

    private func allDayItems(for date: Date) -> [CustomWeekItem] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return []
        }

        return store.allDayScheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar).map { occurrence in
            let event = occurrence.event
            return CustomWeekItem(
                id: occurrence.id,
                selection: .scheduledEvent(
                    event.id,
                    occurrence: ScheduledOccurrenceContext(
                        startTime: occurrence.occurrenceStartTime,
                        endTime: occurrence.occurrenceEndTime
                    )
                ),
                title: event.title,
                category: event.category,
                isAllDay: true,
                visibleStart: max(occurrence.occurrenceStartTime, dayInterval.start),
                visibleEnd: min(occurrence.occurrenceEndTime, dayInterval.end)
            )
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

private struct CustomWeekDay: Identifiable {
    var date: Date
    var allDayItems: [CustomWeekItem]
    var items: [CustomWeekItem]
    var deadlines: [DeadlineItem]
    var highImportanceMemos: [PersistedTinyTaskItem]
    var memos: [PersistedTinyTaskItem]
    var hiddenMemoCount: Int

    var id: Date {
        date
    }
}

private struct CustomWeekItem: Identifiable {
    var id: String
    var selection: SelectedTimelineItem
    var title: String
    var category: LifeCategory
    var isAllDay: Bool
    var visibleStart: Date
    var visibleEnd: Date

    var categoryColor: Color {
        CategoryColor.color(for: category.colorName)
    }
}

private struct CustomWeekDayCell: View {
    var day: CustomWeekDay
    var dateLabel: String
    var calendar: Calendar
    var onSelectItem: (SelectedTimelineItem) -> Void
    var onSelectDeadline: (DeadlineItem) -> Void
    var onToggleMemo: (PersistedTinyTaskItem) -> Void
    var onSelectMemo: (PersistedTinyTaskItem) -> Void
    var onDeleteMemo: (PersistedTinyTaskItem) -> Void
    var onExpandMemos: (Date) -> Void

    private let cellPadding: CGFloat = 5
    private let headerHeight: CGFloat = 26
    private let headerSpacing: CGFloat = 4
    private let sectionSpacing: CGFloat = 3
    private let highImportanceRowHeight: CGFloat = 20
    private let highImportanceRowSpacing: CGFloat = 2
    private let maxVisibleHighImportanceMemos = 2
    private let fullRowHeight: CGFloat = 16
    private let compactRowHeight: CGFloat = 14
    private let dotRowHeight: CGFloat = 10
    private let memoRowHeight: CGFloat = 14
    private let itemSpacing: CGFloat = 2
    private let minimumFullRowWidth: CGFloat = 52
    private let minimumCompactWidth: CGFloat = 74

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: headerSpacing) {
                dayHeader

                dayContent(width: proxy.size.width, height: proxy.size.height)
            }
            .padding(cellPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.secondary.opacity(0.14))
                    .frame(width: 1)
            }
        }
    }

    private var dayHeader: some View {
        HStack(spacing: 4) {
            Text(dateLabel)
                .font(AppTypography.text(.caption, weight: .semibold))

            if calendar.isDateInToday(day.date) {
                Circle()
                    .fill(.blue)
                    .frame(width: 5, height: 5)
            }
        }
        .frame(height: headerHeight)
        .lineLimit(1)
    }

    @ViewBuilder
    private func dayContent(width: CGFloat, height: CGFloat) -> some View {
        let availableWidth = max(width - cellPadding * 2, 0)
        let availableHeight = max(
            height - cellPadding * 2 - headerHeight - headerSpacing,
            0
        )
        let upperEntries = headerEntries
        let lowerEntries = timelineEntries
        let importantHeight = day.highImportanceMemos.isEmpty ? 0 : highImportanceSectionHeight
        let importantSpacing = importantHeight > 0 ? sectionSpacing : 0
        let memoHeight = day.memos.isEmpty && day.hiddenMemoCount == 0
            ? 0
            : memoSectionHeight
        let memoSpacing = memoHeight > 0 ? sectionSpacing : 0
        let entrySpacing = !upperEntries.isEmpty && !lowerEntries.isEmpty ? sectionSpacing : 0
        let entriesHeight = max(
            availableHeight
                - importantHeight
                - importantSpacing
                - memoHeight
                - memoSpacing
                - entrySpacing,
            0
        )
        let upperHeight = upperEntries.isEmpty
            ? 0
            : min(naturalHeight(for: upperEntries, availableWidth: availableWidth), lowerEntries.isEmpty ? entriesHeight : entriesHeight * 0.45)
        let lowerHeight = lowerEntries.isEmpty
            ? 0
            : max(entriesHeight - upperHeight - entrySpacing, 0)

        VStack(alignment: .leading, spacing: sectionSpacing) {
            if importantHeight > 0 {
                highImportanceSection
                    .frame(height: importantHeight, alignment: .topLeading)
            }

            if !upperEntries.isEmpty {
                adaptiveItems(
                    entries: upperEntries,
                    width: availableWidth,
                    height: upperHeight
                )
                .frame(height: upperHeight, alignment: .topLeading)
            }

            if memoHeight > 0 {
                memoSection
                    .frame(height: memoHeight, alignment: .topLeading)
            }

            if !lowerEntries.isEmpty {
                adaptiveItems(
                    entries: lowerEntries,
                    width: availableWidth,
                    height: lowerHeight
                )
                .frame(height: lowerHeight, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: availableHeight, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder
    private func adaptiveItems(
        entries: [CustomWeekDayEntry],
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        switch displayMode(
            entries: entries,
            availableWidth: width,
            availableHeight: height
        ) {
        case .fullRows:
            fullRowItems(entries: entries)
        case .compact:
            compactItems(entries: entries)
        case .dots:
            dotItems(entries: entries, overflowCount: 0)
        case .overflow:
            overflowDotItems(entries: entries, availableHeight: height)
        }
    }

    private func fullRowItems(entries: [CustomWeekDayEntry]) -> some View {
        VStack(alignment: .leading, spacing: itemSpacing) {
            ForEach(entries) { entry in
                fullRowEntry(entry)
            }
        }
    }

    private func compactItems(entries: [CustomWeekDayEntry]) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 3),
            GridItem(.flexible(), spacing: 3),
        ]

        return LazyVGrid(columns: columns, alignment: .leading, spacing: 2) {
            ForEach(entries) { entry in
                compactEntry(entry)
            }
        }
    }

    private func overflowDotItems(
        entries: [CustomWeekDayEntry],
        availableHeight: CGFloat
    ) -> some View {
        let rowCount = max(Int(availableHeight / dotRowHeight), 1)
        let capacity = rowCount * 3
        let displayedCount = max(min(entries.count, capacity - 1), 0)

        return dotItems(
            entries: Array(entries.prefix(displayedCount)),
            overflowCount: entries.count - displayedCount
        )
    }

    private func dotItems(
        entries displayedEntries: [CustomWeekDayEntry],
        overflowCount: Int
    ) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

        return LazyVGrid(columns: columns, alignment: .leading, spacing: 3) {
            ForEach(displayedEntries) { entry in
                dotEntry(entry)
            }

            if overflowCount > 0 {
                Text("+\(overflowCount)")
                    .font(AppTypography.text(.caption2, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    private func displayMode(
        entries: [CustomWeekDayEntry],
        availableWidth: CGFloat,
        availableHeight: CGFloat
    ) -> CustomWeekDayDisplayMode {
        guard !entries.isEmpty else {
            return .fullRows
        }

        if availableWidth >= minimumFullRowWidth,
           requiredHeight(
               itemCount: entries.count,
               columns: 1,
               rowHeight: fullRowHeight
           ) <= availableHeight {
            return .fullRows
        }

        if availableWidth >= minimumCompactWidth,
           requiredHeight(
               itemCount: entries.count,
               columns: 2,
               rowHeight: compactRowHeight
           ) <= availableHeight {
            return .compact
        }

        let dotHeight = requiredHeight(
            itemCount: entries.count,
            columns: 3,
            rowHeight: dotRowHeight
        )
        return dotHeight <= availableHeight ? .dots : .overflow
    }

    private func naturalHeight(
        for entries: [CustomWeekDayEntry],
        availableWidth: CGFloat
    ) -> CGFloat {
        guard !entries.isEmpty else {
            return 0
        }

        if availableWidth >= minimumFullRowWidth {
            return requiredHeight(
                itemCount: entries.count,
                columns: 1,
                rowHeight: fullRowHeight
            )
        }

        if availableWidth >= minimumCompactWidth {
            return requiredHeight(
                itemCount: entries.count,
                columns: 2,
                rowHeight: compactRowHeight
            )
        }

        return requiredHeight(
            itemCount: entries.count,
            columns: 3,
            rowHeight: dotRowHeight
        )
    }

    private func requiredHeight(
        itemCount: Int,
        columns: Int,
        rowHeight: CGFloat
    ) -> CGFloat {
        guard itemCount > 0 else {
            return 0
        }

        let rowCount = (itemCount + columns - 1) / columns
        return CGFloat(rowCount) * rowHeight
    }

    private func categoryDot(for item: CustomWeekItem, size: CGFloat) -> some View {
        Circle()
            .fill(item.categoryColor)
            .frame(width: size, height: size)
    }

    private var headerEntries: [CustomWeekDayEntry] {
        day.allDayItems.map { CustomWeekDayEntry.allDay($0) }
            + day.deadlines.map { CustomWeekDayEntry.deadline($0) }
    }

    private var timelineEntries: [CustomWeekDayEntry] {
        day.items.map { CustomWeekDayEntry.timeline($0) }
    }

    private var memoSectionHeight: CGFloat {
        let rowCount = day.memos.count + (day.hiddenMemoCount > 0 ? 1 : 0)
        guard rowCount > 0 else {
            return 0
        }

        return CGFloat(rowCount) * memoRowHeight + 8
    }

    private var visibleHighImportanceMemos: [PersistedTinyTaskItem] {
        Array(day.highImportanceMemos.prefix(maxVisibleHighImportanceMemos))
    }

    private var hiddenHighImportanceCount: Int {
        max(0, day.highImportanceMemos.count - visibleHighImportanceMemos.count)
    }

    private var highImportanceSectionHeight: CGFloat {
        let rowCount = visibleHighImportanceMemos.count + (hiddenHighImportanceCount > 0 ? 1 : 0)
        guard rowCount > 0 else {
            return 0
        }

        return CGFloat(rowCount) * highImportanceRowHeight
            + CGFloat(max(rowCount - 1, 0)) * highImportanceRowSpacing
            + 6
    }

    private var highImportanceSection: some View {
        VStack(alignment: .leading, spacing: highImportanceRowSpacing) {
            ForEach(visibleHighImportanceMemos, id: \.id) { memo in
                HighImportanceMemoChipView(
                    memo: memo,
                    isCompact: true,
                    onToggle: {
                        onToggleMemo(memo)
                    },
                    onEdit: {
                        onSelectMemo(memo)
                    },
                    onDelete: {
                        onDeleteMemo(memo)
                    }
                )
                .frame(height: highImportanceRowHeight, alignment: .leading)
            }

            if hiddenHighImportanceCount > 0 {
                Text("+\(hiddenHighImportanceCount)")
                    .font(AppTypography.text(.caption2, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 18)
                    .frame(height: highImportanceRowHeight, alignment: .leading)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var memoSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(day.memos, id: \.id) { memo in
                CustomWeekMemoRow(
                    memo: memo,
                    onToggle: {
                        onToggleMemo(memo)
                    },
                    onEdit: {
                        onSelectMemo(memo)
                    },
                    onDelete: {
                        onDeleteMemo(memo)
                    }
                )
            }

            if day.hiddenMemoCount > 0 {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        onExpandMemos(day.date)
                    }
                } label: {
                    Text("+\(day.hiddenMemoCount) more")
                        .font(AppTypography.text(.caption2, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.leading, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: memoRowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.secondary.opacity(0.07))
        )
    }

    private func fullRowEntry(_ entry: CustomWeekDayEntry) -> some View {
        Button {
            handleEntryTap(entry)
        } label: {
            switch entry {
            case let .allDay(item):
                Text(item.title)
                    .font(AppTypography.text(.caption2, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 5)
                    .frame(maxWidth: .infinity, minHeight: fullRowHeight, alignment: .leading)
                    .background(item.categoryColor, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            default:
                HStack(spacing: 3) {
                    entryMarker(entry, size: 6)

                    switch entry {
                    case let .deadline(deadline):
                        Text(deadline.title)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    case let .timeline(item):
                        Text(DateFormatting.clockTime24Hour(item.visibleStart, calendar: calendar))
                            .font(AppTypography.number(.caption2))
                            .monospacedDigit()
                            .layoutPriority(1)

                        Text(item.title)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    case .allDay:
                        EmptyView()
                    }
                }
                .font(AppTypography.text(.caption2))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
        .buttonStyle(.plain)
    }

    private func compactEntry(_ entry: CustomWeekDayEntry) -> some View {
        Button {
            handleEntryTap(entry)
        } label: {
            HStack(spacing: 3) {
                entryMarker(entry, size: 6)

                Text(compactTitle(for: entry))
                    .font(AppTypography.text(.caption2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func dotEntry(_ entry: CustomWeekDayEntry) -> some View {
        Button {
            handleEntryTap(entry)
        } label: {
            switch entry {
            default:
                entryMarker(entry, size: 7)
                .frame(
                    maxWidth: .infinity,
                    minHeight: dotRowHeight,
                    alignment: .center
                )
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func entryMarker(_ entry: CustomWeekDayEntry, size: CGFloat) -> some View {
        switch entry {
        case let .allDay(item):
            RoundedRectangle(cornerRadius: 2)
                .fill(item.categoryColor)
                .frame(width: size + 3, height: size)
        case .deadline:
            Image(systemName: "square")
                .font(.system(size: size + 2, weight: .medium))
                .foregroundStyle(.secondary)
        case let .timeline(item):
            categoryDot(for: item, size: size)
        }
    }

    private func compactTitle(for entry: CustomWeekDayEntry) -> String {
        switch entry {
        case let .allDay(item):
            return item.title
        case let .deadline(deadline):
            return deadline.title
        case let .timeline(item):
            return DateFormatting.clockTime24Hour(item.visibleStart, calendar: calendar)
        }
    }

    private func handleEntryTap(_ entry: CustomWeekDayEntry) {
        switch entry {
        case let .allDay(item):
            onSelectItem(item.selection)
        case let .deadline(deadline):
            onSelectDeadline(deadline)
        case let .timeline(item):
            onSelectItem(item.selection)
        }
    }
}

private struct CustomWeekMemoRow: View {
    let memo: PersistedTinyTaskItem
    var onToggle: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void

    private var isCompleted: Bool {
        memo.completedAt != nil
    }

    private var urgency: TinyTaskUrgency {
        TinyTaskPresentation.urgency(for: memo)
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onToggle) {
                Image(systemName: isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(urgency.controlColor)
                    .frame(width: 12, height: 12)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isCompleted ? "Mark memo incomplete" : "Mark memo complete")

            Button(action: onEdit) {
                Text(TinyTaskPresentation.displayTitle(for: memo))
                    .font(AppTypography.text(.caption2))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .strikethrough(isCompleted, color: .secondary)
                    .foregroundStyle(urgency.textColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .frame(height: 14, alignment: .center)
        .contextMenu {
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}

private enum CustomWeekDayDisplayMode {
    case fullRows
    case compact
    case dots
    case overflow
}

private enum CustomWeekDayEntry: Identifiable {
    case allDay(CustomWeekItem)
    case deadline(DeadlineItem)
    case timeline(CustomWeekItem)

    var id: String {
        switch self {
        case let .allDay(item):
            "all-day-\(item.id)"
        case let .deadline(deadline):
            "deadline-\(deadline.id)"
        case let .timeline(item):
            item.id
        }
    }
}
