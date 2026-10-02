import Foundation
import SwiftUI

struct MonthCalendarView: View {
    @ObservedObject var store: CalendarStore
    @Binding var anchorDate: Date
    @State private var selectedDetailItem: SelectedTimelineItem?
    @State private var pendingEditItem: SelectedTimelineItem?
    @State private var selectedDeadlineDetail: DeadlineItem?
    @State private var pendingEditDeadline: DeadlineItem?
    @State private var selectedDeadlineEditor: DeadlineItem?
    @State private var editingTinyTask: TinyTaskEditTarget?
    @State private var duplicatingTinyTask: TinyTaskEditTarget?

    private let calendar: Calendar
    private let onSelectDate: (Date) -> Void
    private let onEditItem: (SelectedTimelineItem) -> Void
    private let onCreateEntry: (TimelineAddRequest) -> Void
    private let gridSpacing: CGFloat = 6
    private let horizontalPadding: CGFloat = 12
    private let verticalPadding: CGFloat = 10
    private let weekdayHeaderHeight: CGFloat = 20
    private let horizontalSwipeThreshold: CGFloat = 50

    init(
        store: CalendarStore,
        anchorDate: Binding<Date>,
        calendar: Calendar = .current,
        onSelectDate: @escaping (Date) -> Void = { _ in },
        onEditItem: @escaping (SelectedTimelineItem) -> Void = { _ in },
        onCreateEntry: @escaping (TimelineAddRequest) -> Void = { _ in }
    ) {
        self.store = store
        _anchorDate = anchorDate
        self.calendar = calendar
        self.onSelectDate = onSelectDate
        self.onEditItem = onEditItem
        self.onCreateEntry = onCreateEntry
    }

    var body: some View {
        let _ = BodyEvaluationCounter.tick("MonthCalendarView")
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        horizontalMonthNavigation(
            VStack(spacing: 0) {
                header

                Divider()

                GeometryReader { proxy in
                    let dates = gridDates
                    let rowCount = max((dates.count + 6) / 7, 1)
                    let availableWidth = max(proxy.size.width - horizontalPadding * 2, 1)
                    let cellWidth = max(
                        1,
                        (availableWidth - gridSpacing * 6) / 7
                    )
                    let availableGridHeight = max(
                        proxy.size.height
                            - verticalPadding * 2
                            - weekdayHeaderHeight
                            - 8,
                        1
                    )
                    let fittedCellHeight = (
                        availableGridHeight - gridSpacing * CGFloat(rowCount - 1)
                    ) / CGFloat(rowCount)
                    let cellHeight = max(64, fittedCellHeight)
                    let columns = Array(
                        repeating: GridItem(.fixed(cellWidth), spacing: gridSpacing),
                        count: 7
                    )

                    VStack(spacing: 8) {
                        weekdayHeader(cellWidth: cellWidth)

                        ScrollView(.vertical) {
                            LazyVGrid(columns: columns, spacing: gridSpacing) {
                                ForEach(dates, id: \.self) { date in
                                    MonthDayCell(
                                        date: date,
                                        isInDisplayedMonth: calendar.isDate(
                                            date,
                                            equalTo: anchorDate,
                                            toGranularity: .month
                                        ),
                                        isToday: calendar.isDateInToday(date),
                                        allDayItems: allDayItems(on: date),
                                        items: timelineItems(on: date),
                                        deadlines: monthDeadlines(on: date),
                                        highImportanceMemos: highImportanceMemos(on: date),
                                        calendar: calendar,
                                        onSelectDate: {
                                            onSelectDate(date)
                                        },
                                        onSelectItem: { item in
                                            selectedDetailItem = item
                                        },
                                        onSelectDeadline: { deadline in
                                            selectedDeadlineDetail = deadline
                                        },
                                        onToggleHighImportanceMemo: { memo in
                                            store.toggleTinyTaskCompleted(id: memo.id)
                                        },
                                        onEditHighImportanceMemo: { memo in
                                            editingTinyTask = TinyTaskEditTarget(task: memo)
                                        },
                                        onDeleteHighImportanceMemo: { memo in
                                            store.deleteTinyTask(id: memo.id)
                                        },
                                        onCreateEvent: {
                                            presentAddEvent(on: date)
                                        }
                                    )
                                    .frame(height: cellHeight)
                                }
                            }
                        }
                        .scrollIndicators(.visible)
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, verticalPadding)
                }
            }
        )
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
        HStack(spacing: 8) {
            Button {
                moveMonth(by: -1)
            } label: {
                Label("Previous Month", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Text(monthTitle)
                .font(AppTypography.dateHeader(.headline))
                .lineLimit(1)

            Button {
                moveMonth(by: 1)
            } label: {
                Label("Next Month", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Spacer()

            Button("This Month") {
                anchorDate = Date()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var monthTitle: String {
        anchorDate.formatted(.dateTime.month(.wide).year())
    }

    private var monthInterval: DateInterval {
        calendar.dateInterval(of: .month, for: anchorDate)
            ?? DateInterval(start: calendar.startOfDay(for: anchorDate), duration: 30 * 24 * 60 * 60)
    }

    private var gridDates: [Date] {
        guard let lastMonthDay = calendar.date(
            byAdding: .day,
            value: -1,
            to: monthInterval.end
        ) else {
            return []
        }

        let gridStart = calendar.dateInterval(
            of: .weekOfYear,
            for: monthInterval.start
        )?.start ?? monthInterval.start
        let gridEnd = calendar.dateInterval(
            of: .weekOfYear,
            for: lastMonthDay
        )?.end ?? monthInterval.end

        var dates: [Date] = []
        var date = calendar.startOfDay(for: gridStart)

        while date < gridEnd, dates.count < 42 {
            dates.append(date)
            guard let nextDate = calendar.date(byAdding: .day, value: 1, to: date) else {
                break
            }
            date = nextDate
        }

        return dates
    }

    private var orderedWeekdaySymbols: [String] {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        guard !symbols.isEmpty else {
            return []
        }

        let firstIndex = min(max(calendar.firstWeekday - 1, 0), symbols.count - 1)
        return (0..<symbols.count).map { offset in
            symbols[(firstIndex + offset) % symbols.count]
        }
    }

    private func weekdayHeader(cellWidth: CGFloat) -> some View {
        HStack(spacing: gridSpacing) {
            ForEach(Array(orderedWeekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(AppTypography.dateHeader(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: cellWidth, height: weekdayHeaderHeight)
            }
        }
    }

    private func timelineItems(on date: Date) -> [MonthCalendarItem] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return []
        }

        let scheduledItems = store.timedScheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar).map { occurrence in
            let event = occurrence.event
            return MonthCalendarItem(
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
                visibleStartTime: max(occurrence.occurrenceStartTime, dayInterval.start),
                visibleEndTime: min(occurrence.occurrenceEndTime, dayInterval.end)
            )
        }
        let actualItems = store.actualSessions(on: date, calendar: calendar).map { session in
            MonthCalendarItem(
                id: "actual-\(session.id)",
                selection: .actualSession(session.id),
                title: session.title,
                category: session.category,
                isAllDay: false,
                visibleStartTime: max(session.startTime, dayInterval.start),
                visibleEndTime: min(session.endTime, dayInterval.end)
            )
        }

        return (scheduledItems + actualItems).sorted {
            if $0.visibleStartTime == $1.visibleStartTime {
                return $0.visibleEndTime < $1.visibleEndTime
            }

            return $0.visibleStartTime < $1.visibleStartTime
        }
    }

    private func allDayItems(on date: Date) -> [MonthCalendarItem] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return []
        }

        return store.allDayScheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar).map { occurrence in
            let event = occurrence.event
            return MonthCalendarItem(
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
                visibleStartTime: max(occurrence.occurrenceStartTime, dayInterval.start),
                visibleEndTime: min(occurrence.occurrenceEndTime, dayInterval.end)
            )
        }
    }

    private func monthDeadlines(on date: Date) -> [DeadlineItem] {
        store.deadlines(overlapping: date, calendar: calendar)
            .filter { !$0.isCompleted }
    }

    private func highImportanceMemos(on date: Date) -> [PersistedTinyTaskItem] {
        TinyTaskPresentation.highImportanceTasks(
            from: store.tinyTasks,
            for: date,
            calendar: calendar,
            allowNoDateOnPastDays: false
        )
    }

    private func moveMonth(by offset: Int) {
        let monthStart = monthInterval.start
        anchorDate = calendar.date(byAdding: .month, value: offset, to: monthStart)
            ?? anchorDate
    }

    @ViewBuilder
    private func horizontalMonthNavigation<Content: View>(_ content: Content) -> some View {
        #if os(macOS)
        content.macHorizontalScrollNavigation(
            threshold: horizontalSwipeThreshold
        ) { monthOffset in
            moveMonth(by: monthOffset)
        }
        #else
        content.simultaneousGesture(horizontalMonthSwipeGesture)
        #endif
    }

    private var horizontalMonthSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                handleHorizontalMonthSwipe(value)
            }
    }

    private func handleHorizontalMonthSwipe(_ value: DragGesture.Value) {
        let horizontalDistance = value.translation.width
        let verticalDistance = value.translation.height

        guard abs(horizontalDistance) >= horizontalSwipeThreshold,
              abs(horizontalDistance) > abs(verticalDistance) else {
            return
        }

        moveMonth(by: horizontalDistance < 0 ? -1 : 1)
    }

    private func presentAddEvent(on date: Date) {
        let startTime = defaultMonthEventStartTime(on: date)
        let endTime = calendar.date(byAdding: .hour, value: 1, to: startTime)
            ?? startTime.addingTimeInterval(60 * 60)

        onCreateEntry(
            TimelineAddRequest(
                kind: defaultMonthEventKind(for: date),
                startTime: startTime,
                endTime: endTime
            )
        )
    }

    private func defaultMonthEventStartTime(on date: Date) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: startOfDay)
            ?? startOfDay.addingTimeInterval(9 * 60 * 60)
    }

    private func defaultMonthEventKind(for date: Date, now: Date = .now) -> TimelineAddKind {
        let selectedDay = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: now)

        if selectedDay < today {
            return .actual
        }

        if selectedDay > today {
            return .scheduled
        }

        return calendar.component(.hour, from: now) < 12 ? .scheduled : .actual
    }

    private func openPendingEditor() {
        guard let item = pendingEditItem else {
            return
        }

        pendingEditItem = nil
        DispatchQueue.main.async {
            onEditItem(item)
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

private struct MonthCalendarItem: Identifiable {
    var id: String
    var selection: SelectedTimelineItem
    var title: String
    var category: LifeCategory
    var isAllDay: Bool
    var visibleStartTime: Date
    var visibleEndTime: Date

    var categoryColor: Color {
        CategoryColor.color(for: category.colorName)
    }
}

private struct MonthDayCell: View {
    var date: Date
    var isInDisplayedMonth: Bool
    var isToday: Bool
    var allDayItems: [MonthCalendarItem]
    var items: [MonthCalendarItem]
    var deadlines: [DeadlineItem]
    var highImportanceMemos: [PersistedTinyTaskItem]
    var calendar: Calendar
    var onSelectDate: () -> Void
    var onSelectItem: (SelectedTimelineItem) -> Void
    var onSelectDeadline: (DeadlineItem) -> Void
    var onToggleHighImportanceMemo: (PersistedTinyTaskItem) -> Void
    var onEditHighImportanceMemo: (PersistedTinyTaskItem) -> Void
    var onDeleteHighImportanceMemo: (PersistedTinyTaskItem) -> Void
    var onCreateEvent: () -> Void

    private let cellPadding: CGFloat = 5
    private let dayHeaderHeight: CGFloat = 22
    private let headerSpacing: CGFloat = 4
    private let highImportanceRowHeight: CGFloat = 20
    private let highImportanceRowSpacing: CGFloat = 2
    private let fullRowHeight: CGFloat = 16
    private let compactRowHeight: CGFloat = 14
    private let dotRowHeight: CGFloat = 10
    private let itemSpacing: CGFloat = 2
    private let minimumFullRowWidth: CGFloat = 52
    private let minimumCompactWidth: CGFloat = 74

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Button(action: onSelectDate) {
                    Color.clear
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "Open \(date.formatted(date: .long, time: .omitted))"
                )

                VStack(alignment: .leading, spacing: 4) {
                    dayNumber
                        .allowsHitTesting(false)

                    ZStack(alignment: .topLeading) {
                        Button(action: onCreateEvent) {
                            Color.clear
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            "Add event on \(date.formatted(date: .long, time: .omitted))"
                        )

                        contentItems(width: proxy.size.width, height: proxy.size.height)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .padding(cellPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
            }
            .opacity(isInDisplayedMonth ? 1 : 0.45)
        }
    }

    @ViewBuilder
    private var dayNumber: some View {
        let number = calendar.component(.day, from: date)

        if isToday {
            Text("\(number)")
                .font(AppTypography.dateHeader(.caption, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(.blue, in: Circle())
        } else {
            Text("\(number)")
                .font(AppTypography.dateHeader(.caption, weight: .semibold))
                .frame(height: 22)
        }
    }

    @ViewBuilder
    private func contentItems(width: CGFloat, height: CGFloat) -> some View {
        let importantHeight = highImportanceSectionHeight
        VStack(alignment: .leading, spacing: importantHeight > 0 ? 2 : 0) {
            if importantHeight > 0 {
                highImportanceSection
                    .frame(height: importantHeight, alignment: .topLeading)
            }

            adaptiveItems(
                width: width,
                height: max(height - importantHeight - (importantHeight > 0 ? 2 : 0), 0)
            )
        }
    }

    @ViewBuilder
    private func adaptiveItems(width: CGFloat, height: CGFloat) -> some View {
        let availableContentWidth = max(width - cellPadding * 2, 0)
        let availableContentHeight = max(
            height - cellPadding * 2 - dayHeaderHeight - headerSpacing,
            0
        )

        switch displayMode(
            availableWidth: availableContentWidth,
            availableHeight: availableContentHeight
        ) {
        case .fullRows:
            fullRowItems
        case .compact:
            compactItems
        case .dots:
            dotItems(entries: displayEntries, overflowCount: 0)
        case .overflow:
            overflowDotItems(availableHeight: availableContentHeight)
        }
    }

    private var visibleHighImportanceMemos: [PersistedTinyTaskItem] {
        Array(highImportanceMemos.prefix(2))
    }

    private var hiddenHighImportanceCount: Int {
        max(0, highImportanceMemos.count - visibleHighImportanceMemos.count)
    }

    private var highImportanceSectionHeight: CGFloat {
        let rowCount = visibleHighImportanceMemos.count + (hiddenHighImportanceCount > 0 ? 1 : 0)
        guard rowCount > 0 else {
            return 0
        }

        return CGFloat(rowCount) * highImportanceRowHeight
            + CGFloat(max(rowCount - 1, 0)) * highImportanceRowSpacing
    }

    private var highImportanceSection: some View {
        VStack(alignment: .leading, spacing: highImportanceRowSpacing) {
            ForEach(visibleHighImportanceMemos, id: \.id) { memo in
                HighImportanceMemoChipView(
                    memo: memo,
                    isCompact: true,
                    onToggle: {
                        onToggleHighImportanceMemo(memo)
                    },
                    onEdit: {
                        onEditHighImportanceMemo(memo)
                    },
                    onDelete: {
                        onDeleteHighImportanceMemo(memo)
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
    }

    private var fullRowItems: some View {
        VStack(alignment: .leading, spacing: itemSpacing) {
            ForEach(displayEntries) { entry in
                fullRowEntry(entry)
            }
        }
    }

    private var compactItems: some View {
        let columns = [
            GridItem(.flexible(), spacing: 3),
            GridItem(.flexible(), spacing: 3),
        ]

        return LazyVGrid(columns: columns, alignment: .leading, spacing: 2) {
            ForEach(displayEntries) { entry in
                compactEntry(entry)
            }
        }
    }

    private func overflowDotItems(availableHeight: CGFloat) -> some View {
        let rowCount = max(Int(availableHeight / dotRowHeight), 1)
        let capacity = rowCount * 3
        let displayedCount = max(min(displayEntries.count, capacity - 1), 0)
        let overflowCount = displayEntries.count - displayedCount

        return dotItems(
            entries: Array(displayEntries.prefix(displayedCount)),
            overflowCount: overflowCount
        )
    }

    private func dotItems(
        entries displayedEntries: [MonthDayCellEntry],
        overflowCount: Int
    ) -> some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 2),
            count: 3
        )

        return LazyVGrid(columns: columns, alignment: .leading, spacing: 3) {
            ForEach(displayedEntries) { entry in
                dotEntry(entry)
            }

            if overflowCount > 0 {
                overflowLabel(overflowCount)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    private func displayMode(
        availableWidth: CGFloat,
        availableHeight: CGFloat
    ) -> MonthDayCellDisplayMode {
        guard !displayEntries.isEmpty else {
            return .fullRows
        }

        let fullRequiredHeight = requiredHeight(
            itemCount: displayEntries.count,
            columns: 1,
            rowHeight: fullRowHeight
        )
        if availableWidth >= minimumFullRowWidth,
           fullRequiredHeight <= availableHeight {
            return .fullRows
        }

        let compactRequiredHeight = requiredHeight(
            itemCount: displayEntries.count,
            columns: 2,
            rowHeight: compactRowHeight
        )
        if availableWidth >= minimumCompactWidth,
           compactRequiredHeight <= availableHeight {
            return .compact
        }

        let dotRequiredHeight = requiredHeight(
            itemCount: displayEntries.count,
            columns: 3,
            rowHeight: dotRowHeight
        )
        return dotRequiredHeight <= availableHeight ? .dots : .overflow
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

    private func categoryDot(for item: MonthCalendarItem, size: CGFloat) -> some View {
        Circle()
            .fill(item.categoryColor)
            .frame(width: size, height: size)
    }

    private var displayEntries: [MonthDayCellEntry] {
        allDayItems.map { MonthDayCellEntry.allDay($0) }
            + deadlines.map { MonthDayCellEntry.deadline($0) }
            + items.map { MonthDayCellEntry.timeline($0) }
    }

    private func fullRowEntry(_ entry: MonthDayCellEntry) -> some View {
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
                        Text(DateFormatting.clockTime24Hour(item.visibleStartTime, calendar: calendar))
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

    private func compactEntry(_ entry: MonthDayCellEntry) -> some View {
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

    private func dotEntry(_ entry: MonthDayCellEntry) -> some View {
        Button {
            handleEntryTap(entry)
        } label: {
            entryMarker(entry, size: 7)
                .frame(
                    maxWidth: .infinity,
                    minHeight: dotRowHeight,
                    alignment: .center
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func entryMarker(_ entry: MonthDayCellEntry, size: CGFloat) -> some View {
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

    private func compactTitle(for entry: MonthDayCellEntry) -> String {
        switch entry {
        case let .allDay(item):
            return item.title
        case let .deadline(deadline):
            return deadline.title
        case let .timeline(item):
            return DateFormatting.clockTime24Hour(item.visibleStartTime, calendar: calendar)
        }
    }

    private func handleEntryTap(_ entry: MonthDayCellEntry) {
        switch entry {
        case let .allDay(item):
            onSelectItem(item.selection)
        case let .deadline(deadline):
            onSelectDeadline(deadline)
        case let .timeline(item):
            onSelectItem(item.selection)
        }
    }

    private func overflowLabel(_ count: Int) -> some View {
        Text("+\(count)")
            .font(AppTypography.text(.caption2, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

private enum MonthDayCellDisplayMode {
    case fullRows
    case compact
    case dots
    case overflow
}

private enum MonthDayCellEntry: Identifiable {
    case allDay(MonthCalendarItem)
    case deadline(DeadlineItem)
    case timeline(MonthCalendarItem)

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
