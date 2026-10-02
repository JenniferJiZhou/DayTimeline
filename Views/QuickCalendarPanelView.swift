import Foundation
import SwiftUI

enum QuickCalendarPanelPresentation {
    case inline
    case sheet
}

struct QuickCalendarPanelView: View {
    @ObservedObject var store: CalendarStore
    @State private var selectedDate: Date
    @State private var displayedMonth: Date
    @State private var selectedDetailItem: SelectedTimelineItem?
    @State private var pendingEditItem: SelectedTimelineItem?
    @State private var selectedEditorItem: SelectedTimelineItem?
    @State private var selectedDeadline: DeadlineItem?
    @State private var pendingEditDeadline: DeadlineItem?
    @State private var selectedDeadlineEditor: DeadlineItem?

    private let calendar: Calendar
    private let presentation: QuickCalendarPanelPresentation
    private let onClose: () -> Void
    private let onGoToDay: (Date) -> Void

    init(
        store: CalendarStore,
        initialSelectedDate: Date,
        calendar: Calendar = .current,
        presentation: QuickCalendarPanelPresentation = .sheet,
        onClose: @escaping () -> Void,
        onGoToDay: @escaping (Date) -> Void
    ) {
        let normalizedDate = calendar.startOfDay(for: initialSelectedDate)

        self.store = store
        self.calendar = calendar
        self.presentation = presentation
        self.onClose = onClose
        self.onGoToDay = onGoToDay
        _selectedDate = State(initialValue: normalizedDate)
        _displayedMonth = State(
            initialValue: calendar.dateInterval(of: .month, for: normalizedDate)?.start
                ?? normalizedDate
        )
    }

    @ViewBuilder
    var body: some View {
        let _ = BodyEvaluationCounter.tick("QuickCalendarPanelView")
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        switch presentation {
        case .inline:
            panelContent

        case .sheet:
            NavigationStack {
                panelContent
                    .navigationTitle("Quick Calendar")
            }
            .frame(
                minWidth: 320,
                idealWidth: 480,
                idealHeight: 680
            )
            .presentationDetents([.large])
        }
    }

    private var panelContent: some View {
        VStack(spacing: 0) {
            if presentation == .inline {
                Text("Quick Calendar")
                    .font(AppTypography.text(.headline))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 12)

                Divider()
            }

            VStack(spacing: 0) {
                ScrollView(.vertical) {
                    VStack(spacing: 18) {
                        monthCalendar

                        Divider()

                        selectedDayOverview
                    }
                    .padding()
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.visible)

                Divider()

                actionBar
            }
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
        .sheet(item: $selectedEditorItem) { item in
            NavigationStack {
                timelineEditView(for: item)
            }
        }
        .sheet(
            item: $selectedDeadline,
            onDismiss: openPendingDeadlineEditor
        ) { deadline in
            NavigationStack {
                DeadlineDetailView(
                    store: store,
                    deadline: deadline,
                    onEdit: {
                        pendingEditDeadline = deadline
                        selectedDeadline = nil
                    }
                )
            }
        }
        .sheet(item: $selectedDeadlineEditor) { deadline in
            NavigationStack {
                deadlineEditView(for: deadline)
            }
        }
    }

    private var monthCalendar: some View {
        VStack(spacing: 12) {
            monthHeader
            weekdayHeader

            LazyVGrid(columns: dayColumns, spacing: 5) {
                ForEach(calendarDates, id: \.self) { date in
                    dateButton(for: date)
                }
            }
        }
    }

    private var monthHeader: some View {
        HStack(spacing: 10) {
            Button {
                moveMonth(by: -1)
            } label: {
                Label("Previous Month", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Text(monthTitle)
                .font(AppTypography.text(.headline))
                .lineLimit(1)
                .frame(maxWidth: .infinity)

            Button {
                moveMonth(by: 1)
            } label: {
                Label("Next Month", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var weekdayHeader: some View {
        LazyVGrid(columns: dayColumns, spacing: 5) {
            ForEach(Array(orderedWeekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 20)
            }
        }
    }

    private func dateButton(for date: Date) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isInDisplayedMonth = calendar.isDate(
            date,
            equalTo: displayedMonth,
            toGranularity: .month
        )

        return Button {
            selectedDate = calendar.startOfDay(for: date)
        } label: {
            Text("\(calendar.component(.day, from: date))")
                .font(AppTypography.number(.body))
                .frame(maxWidth: .infinity, minHeight: 34)
                .foregroundStyle(
                    isSelected
                        ? Color.white
                        : (isInDisplayedMonth ? Color.primary : Color.secondary)
                )
                .background {
                    if isSelected {
                        Circle()
                            .fill(Color.accentColor)
                    } else if calendar.isDateInToday(date) {
                        Circle()
                            .stroke(Color.accentColor, lineWidth: 1.5)
                            .padding(3)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(date: .long, time: .omitted))
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }

    private var selectedDayOverview: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Selected Day")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)

                Text(selectedDayTitle)
                    .font(AppTypography.text(.headline))
            }

            Text("Events")
                .font(AppTypography.text(.headline))

            if selectedDayItems.isEmpty {
                Text("No events for this day.")
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(selectedDayItems) { item in
                        eventRow(item)
                    }
                }
            }

            Divider()

            DeadlineListSectionView(
                deadlines: selectedDayDeadlines,
                showsEmptyState: true,
                onToggleCompletion: store.toggleDeadlineCompletion,
                onEdit: { deadline in
                    selectedDeadline = deadline
                }
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func eventRow(_ item: QuickCalendarItem) -> some View {
        if item.isAllDay {
            AllDayScheduledEventRowView(
                title: item.title,
                category: item.category,
                onTap: {
                    selectedDetailItem = item.selection
                }
            )
        } else {
            Button {
                selectedDetailItem = item.selection
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle()
                        .fill(categoryColor(item.category))
                        .frame(width: 7, height: 7)

                    Text(item.timeRange)
                        .font(AppTypography.number(.caption))
                        .foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .leading)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(AppTypography.text(.subheadline, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        HStack(spacing: 6) {
                            Text(item.category.name)

                            Text(item.kind.title)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(item.kind.tint.opacity(0.12), in: Capsule())
                                .foregroundStyle(item.kind.tint)
                        }
                        .font(AppTypography.text(.caption2))
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var actionBar: some View {
        HStack {
            Button {
                onClose()
            } label: {
                Label("Close", systemImage: "xmark")
            }
            .buttonStyle(.bordered)

            Spacer()

            Button("Go to Day") {
                onGoToDay(selectedDate)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var selectedDayItems: [QuickCalendarItem] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: selectedDate) else {
            return []
        }

        let allDayItems = store.allDayScheduledEventOccurrencesForNormalTimeline(on: selectedDate, calendar: calendar).map {
            occurrence in
            let event = occurrence.event
            return quickItem(
                id: occurrence.id,
                kind: .scheduled,
                title: event.title,
                category: event.category,
                startTime: occurrence.occurrenceStartTime,
                endTime: occurrence.occurrenceEndTime,
                dayInterval: dayInterval,
                isAllDay: true,
                selection: .scheduledEvent(
                    event.id,
                    occurrence: ScheduledOccurrenceContext(
                        startTime: occurrence.occurrenceStartTime,
                        endTime: occurrence.occurrenceEndTime
                    )
                )
            )
        }

        let scheduledItems = store.timedScheduledEventOccurrencesForNormalTimeline(on: selectedDate, calendar: calendar).map {
            occurrence in
            let event = occurrence.event
            return quickItem(
                id: occurrence.id,
                kind: .scheduled,
                title: event.title,
                category: event.category,
                startTime: occurrence.occurrenceStartTime,
                endTime: occurrence.occurrenceEndTime,
                dayInterval: dayInterval,
                isAllDay: false,
                selection: .scheduledEvent(
                    event.id,
                    occurrence: ScheduledOccurrenceContext(
                        startTime: occurrence.occurrenceStartTime,
                        endTime: occurrence.occurrenceEndTime
                    )
                )
            )
        }
        let actualItems = store.actualSessions(on: selectedDate, calendar: calendar).map {
            session in
            quickItem(
                id: "actual-\(session.id)",
                kind: .actual,
                title: session.title,
                category: session.category,
                startTime: session.startTime,
                endTime: session.endTime,
                dayInterval: dayInterval,
                isAllDay: false,
                selection: .actualSession(session.id)
            )
        }

        let timedItems = (scheduledItems + actualItems).sorted {
            if $0.visibleStart == $1.visibleStart {
                return $0.visibleEnd < $1.visibleEnd
            }

            return $0.visibleStart < $1.visibleStart
        }

        return allDayItems + timedItems
    }

    private var selectedDayDeadlines: [DeadlineItem] {
        store.deadlines(overlapping: selectedDate, calendar: calendar)
    }

    private func quickItem(
        id: String,
        kind: QuickCalendarItem.Kind,
        title: String,
        category: LifeCategory,
        startTime: Date,
        endTime: Date,
        dayInterval: DateInterval,
        isAllDay: Bool,
        selection: SelectedTimelineItem
    ) -> QuickCalendarItem {
        let visibleStart = max(startTime, dayInterval.start)
        let visibleEnd = min(endTime, dayInterval.end)
        let startLabel = DateFormatting.clockTime24Hour(visibleStart, calendar: calendar)
        let endLabel = visibleEnd == dayInterval.end
            ? "24:00"
            : DateFormatting.clockTime24Hour(visibleEnd, calendar: calendar)

        return QuickCalendarItem(
            id: id,
            kind: kind,
            title: title,
            category: category,
            isAllDay: isAllDay,
            visibleStart: visibleStart,
            visibleEnd: visibleEnd,
            timeRange: "\(startLabel) - \(endLabel)",
            selection: selection
        )
    }

    private var monthTitle: String {
        displayedMonth.formatted(.dateTime.month(.wide).year())
    }

    private var selectedDayTitle: String {
        selectedDate.formatted(
            .dateTime.weekday(.wide).month(.abbreviated).day().year()
        )
    }

    private var monthStart: Date {
        calendar.dateInterval(of: .month, for: displayedMonth)?.start
            ?? calendar.startOfDay(for: displayedMonth)
    }

    private var calendarDates: [Date] {
        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingDayCount = (firstWeekday - calendar.firstWeekday + 7) % 7
        let gridStart = calendar.date(
            byAdding: .day,
            value: -leadingDayCount,
            to: monthStart
        ) ?? monthStart

        return (0..<42).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: gridStart).map {
                calendar.startOfDay(for: $0)
            }
        }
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

    private var dayColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 5), count: 7)
    }

    private func moveMonth(by offset: Int) {
        displayedMonth = calendar.date(
            byAdding: .month,
            value: offset,
            to: monthStart
        ) ?? displayedMonth
    }

    private func categoryColor(_ category: LifeCategory) -> Color {
        CategoryColor.color(for: category.colorName)
    }

    @ViewBuilder
    private func timelineEditView(for item: SelectedTimelineItem) -> some View {
        switch item {
        case let .actualSession(id):
            if let session = store.actualSession(id: id) {
                EditActualSessionView(store: store, session: session)
            } else {
                missingTimelineItemView
            }
        case let .scheduledEvent(id, occurrence):
            if let event = store.scheduledEvent(id: id) {
                EditScheduledEventView(
                    store: store,
                    event: event,
                    occurrenceContext: occurrence
                )
            } else {
                missingTimelineItemView
            }
        }
    }

    private var missingTimelineItemView: some View {
        ContentUnavailableView(
            "Item Not Found",
            systemImage: "calendar.badge.exclamationmark",
            description: Text("This timeline item may have already been deleted.")
        )
    }

    private func openPendingEditor() {
        guard let item = pendingEditItem else {
            return
        }

        pendingEditItem = nil
        DispatchQueue.main.async {
            selectedEditorItem = item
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

    private func openPendingDeadlineEditor() {
        guard let deadline = pendingEditDeadline else {
            return
        }

        pendingEditDeadline = nil
        DispatchQueue.main.async {
            selectedDeadlineEditor = deadline
        }
    }
}

private struct QuickCalendarItem: Identifiable {
    enum Kind {
        case scheduled
        case actual

        var title: String {
            switch self {
            case .scheduled: "Scheduled"
            case .actual: "Actual"
            }
        }

        var tint: Color {
            switch self {
            case .scheduled: .blue
            case .actual: .green
            }
        }
    }

    var id: String
    var kind: Kind
    var title: String
    var category: LifeCategory
    var isAllDay: Bool
    var visibleStart: Date
    var visibleEnd: Date
    var timeRange: String
    var selection: SelectedTimelineItem
}
