import Foundation
import SwiftData
import SwiftUI

@MainActor
private final class WeekTimelineGutterState: ObservableObject {
    @Published private(set) var verticalOffsetY: CGFloat = 8 * 56
    private var pendingOffsetY: CGFloat?
    private var scheduled = false

    func schedule(_ offset: CGFloat) {
        pendingOffsetY = max(offset, 0)
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 30.0) { [weak self] in
            guard let self else { return }
            self.scheduled = false
            if let pendingOffsetY = self.pendingOffsetY,
               abs(self.verticalOffsetY - pendingOffsetY) > 0.5 {
                self.verticalOffsetY = pendingOffsetY
            }
            self.pendingOffsetY = nil
        }
    }
}

@MainActor
private final class WeekTimelineViewportState: ObservableObject {
    @Published private(set) var headerHeight: CGFloat = 38
    @Published private(set) var headerSurfaceHeight: CGFloat = 38
    @Published private(set) var footerHeight: CGFloat = 42
    let gutterState = WeekTimelineGutterState()

    private var visibleLogicalIndices: Set<Int> = [0]
    private var metrics: [Int: (header: CGFloat, headerSurface: CGFloat, footer: CGFloat)] = [:]

    func setVisibleLogicalIndices(_ indices: Set<Int>) {
        visibleLogicalIndices = indices
        metrics = metrics.filter { indices.contains($0.key) }
        recomputeCommonMetrics()
    }

    func updateMetrics(
        logicalIndex: Int,
        header: CGFloat,
        headerSurface: CGFloat,
        footer: CGFloat
    ) {
        metrics[logicalIndex] = (header, headerSurface, footer)
        recomputeCommonMetrics()
    }

    private func recomputeCommonMetrics() {
        let visible = visibleLogicalIndices.compactMap { metrics[$0] }
        headerHeight = max(38, visible.map(\.header).max() ?? 38)
        headerSurfaceHeight = min(
            headerHeight,
            max(38, visible.map(\.headerSurface).max() ?? 38)
        )
        footerHeight = max(42, visible.map(\.footer).max() ?? 42)
    }
}

private struct WeekTimelineFixedGutter: View {
    @ObservedObject var viewportState: WeekTimelineViewportState
    @ObservedObject private var gutterState: WeekTimelineGutterState

    init(viewportState: WeekTimelineViewportState) {
        self.viewportState = viewportState
        _gutterState = ObservedObject(wrappedValue: viewportState.gutterState)
    }

    var body: some View {
        let hourLabelWidth: CGFloat = 56
        let hourHeight: CGFloat = 56

        return VStack(spacing: 0) {
            Color.clear
                .frame(width: hourLabelWidth, height: viewportState.headerSurfaceHeight)
                .calendarHeaderSurface()

            GeometryReader { geometry in
                ZStack(alignment: .topTrailing) {
                    ForEach(0...24, id: \.self) { hour in
                        Text(DateFormatting.hourLabel(hour))
                            .font(AppTypography.number(.caption2))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .padding(.trailing, 6)
                            .offset(
                                y: CGFloat(hour) * hourHeight
                                    - 6
                                    - gutterState.verticalOffsetY
                            )
                    }
                }
                .frame(width: hourLabelWidth, height: 24 * hourHeight, alignment: .topTrailing)
                .frame(width: hourLabelWidth, height: geometry.size.height, alignment: .topTrailing)
                .clipped()
                .calendarCanvasBackground()
            }
            .frame(width: hourLabelWidth)
        }
        .frame(width: hourLabelWidth)
        .allowsHitTesting(false)
    }
}

/// Every PersistedPersonalTaskItem field LinkedTaskDisplayResolver reads.
private struct PersonalTaskLinkSignature: Equatable {
    var id: String
    var kind: String
    var title: String
    var categoryName: String?
    var colorHex: String?
    var symbolName: String?
    var isArchived: Bool

    init(_ item: PersistedPersonalTaskItem) {
        id = item.idValue
        kind = item.kindRawValue
        title = item.title
        categoryName = item.categoryName
        colorHex = item.colorHex
        symbolName = item.symbolName
        isArchived = item.isArchived
    }
}

struct WeekTimelineView: View {
    @Environment(TimelineSessionInteraction.self) private var sessionInteraction
    let store: CalendarStore
    var actualSelection: ActualCalendarSelection?
    @Binding var anchorDate: Date
    @Binding var viewMode: CalendarViewMode
    @State private var displayMode: WeekDisplayMode = .timeline
    @State private var circularBaseWeekStart: Date?
    @State private var circularLogicalPosition: CGFloat = 0
    @State private var circularSettledAnchor = 0
    @State private var circularWindowCenter = 0
    @State private var circularWorkingSet = CircularWeekWorkingSet<WeekTimelineBufferWeek>()
    @State private var circularPageRevisions: [Int: Int] = [:]
    @State private var circularPendingLoads: Set<Int> = []
    @State private var circularContentVersion = 0
    @State private var circularVerticalRequest: CircularWeekVerticalRequest?
    @StateObject private var virtualViewportState = WeekTimelineViewportState()
    #if os(macOS)
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue
    @AppStorage(CustomAppearancePreferences.temporalBackgroundChoiceKey)
    private var temporalBackgroundChoiceRawValue = TimelineTemporalBackgroundChoice.off.rawValue
    #endif
    @State private var selectedDetailItem: SelectedTimelineItem?
    @State private var pendingEditItem: SelectedTimelineItem?
    @State private var selectedDeadline: DeadlineItem?
    @State private var pendingEditDeadline: DeadlineItem?
    @State private var selectedDeadlineEditor: DeadlineItem?
    @State private var expandedWeekListDeadlineDays: Set<Date> = []
    @State private var isShowingNewTinyTask = false
    @State private var newTinyTaskDate = Date()
    @State private var editingTinyTask: TinyTaskEditTarget?
    @State private var duplicatingTinyTask: TinyTaskEditTarget?
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var personalTaskItems: [PersistedPersonalTaskItem]

    /// The personal-task fields the linked-task badge reads. Week pages bake that
    /// badge into the working set, and personal-task edits are saved straight to
    /// the model context without touching the store, so this rebuilds the pages.
    private var personalTaskLinkSignature: [PersonalTaskLinkSignature] {
        personalTaskItems.map(PersonalTaskLinkSignature.init)
    }

    private let calendar: Calendar
    private let onCreateEntry: (TimelineAddRequest) -> Void
    private let onSelectItem: (SelectedTimelineItem) -> Void
    private let onSelectDate: (Date) -> Void
    private let onShowQuickCalendar: () -> Void

    init(
        store: CalendarStore,
        anchorDate: Binding<Date>,
        viewMode: Binding<CalendarViewMode>,
        calendar: Calendar = .current,
        onCreateEntry: @escaping (TimelineAddRequest) -> Void = { _ in },
        onSelectItem: @escaping (SelectedTimelineItem) -> Void = { _ in },
        onSelectDate: @escaping (Date) -> Void = { _ in },
        onShowQuickCalendar: @escaping () -> Void = {},
        actualSelection: ActualCalendarSelection? = nil
    ) {
        self.store = store
        self.actualSelection = actualSelection
        _anchorDate = anchorDate
        _viewMode = viewMode
        self.calendar = MondayFirstWeekPolicy.calendar(from: calendar)
        self.onCreateEntry = onCreateEntry
        self.onSelectItem = onSelectItem
        self.onSelectDate = onSelectDate
        self.onShowQuickCalendar = onShowQuickCalendar
    }

    var body: some View {
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        CalendarChromeOverlay(enabled: displayMode == .timeline && actualSelection == nil) {
            header
        } canvas: { topInset in
            content(topOverlayInset: topInset)
        }
        // Outside the displayMode switch so edits made in list mode still
        // refresh the timeline's cached working set.
        .onChange(of: store.contentRevision) { _, _ in
            DispatchQueue.main.async {
                refreshCircularWorkingSet()
            }
        }
        .onChange(of: personalTaskLinkSignature) { _, _ in
            DispatchQueue.main.async {
                refreshCircularWorkingSet()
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
        .sheet(isPresented: $isShowingNewTinyTask) {
            NavigationStack {
                TinyTaskEditSheet(
                    title: "New Memo",
                    initialTitle: "",
                    initialTargetDate: newTinyTaskDate,
                    initialRangeStartDate: newTinyTaskDate,
                    initialRangeStartTime: nil,
                    initialTargetTime: nil,
                    initialRemindAt: nil,
                    initialIsHighImportance: false,
                    onCancel: {
                        isShowingNewTinyTask = false
                    },
                    onSave: { title, targetDate, targetTime, remindAt, isHighImportance, rangeStartDate, rangeStartTime in
                        store.createTinyTask(
                            title: title,
                            targetDate: targetDate,
                            targetTime: targetTime,
                            remindAt: remindAt,
                            isHighImportance: isHighImportance,
                            rangeStartDate: rangeStartDate,
                            rangeStartTime: rangeStartTime
                        )
                        isShowingNewTinyTask = false
                    }
                )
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
            Text(weekRangeTitle)
                .font(AppTypography.dateHeader(size: 26, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)

            Button(action: onShowQuickCalendar) {
                Label("Quick Calendar", systemImage: "calendar")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Spacer()

            Picker("View Mode", selection: $viewMode) {
                ForEach(actualSelection == nil ? CalendarViewMode.allCases : [.day, .week]) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()

            if actualSelection == nil {
            Button(displayModeToggleTitle) {
                toggleDisplayMode()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            }

            Button("Now") {
                let now = Date()
                let todayWeekStart = MondayFirstWeekPolicy.weekStart(
                    containing: now,
                    calendar: calendar
                )
                anchorDate = now
                if displayMode == .timeline {
                    navigateCircularTimeline(
                        to: todayWeekStart,
                        verticalHour: max(calendar.component(.hour, from: now) - 1, 0)
                    )
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal)
        .calendarHeaderVerticalPadding(10, macBottomPadding: 6)
        .calendarHeaderSurface()
    }

    @ViewBuilder
    private func content(topOverlayInset: CGFloat) -> some View {
        switch displayMode {
        case .list:
            weekListContent
        case .timeline:
            circularTimelineContent(topOverlayInset: topOverlayInset)
        }
    }

    private func circularTimelineContent(topOverlayInset: CGFloat) -> some View {
        HStack(spacing: 0) {
            #if !os(macOS)
            WeekTimelineFixedGutter(viewportState: virtualViewportState)
            #endif

            CircularWeekTimelineHost(
                pages: circularTimelinePages,
                initialPosition: circularLogicalPosition,
                verticalRequest: circularVerticalRequest,
                contentVersion: circularContentVersion,
                isSessionDragging: sessionInteraction.isActivelyDragging,
                topOverlayInset: actualSelection == nil ? topOverlayInset : nil,
                callbacks: CircularWeekTimelineCallbacks(
                    onHorizontalIntent: handleHorizontalIntent,
                    onPositionChanged: handleCircularPositionChanged,
                    onSettled: handleCircularSettled,
                    onVerticalOffsetChanged: { offset in
                        #if !os(macOS)
                        virtualViewportState.gutterState.schedule(offset)
                        #endif
                    }
                )
            )
            #if os(macOS)
            .macRightHourLabels(weekZeroStart: circularBaseWeekStart ?? focusedWeekStart, calendar: calendar,
                background: AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue),
                temporalBackground: AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue) == .system
                    ? TimelineTemporalBackgroundChoice.resolved(rawValue: temporalBackgroundChoiceRawValue) : .off)
            #endif
        }
        .onAppear {
            initializeCircularTimelineIfNeeded()
            // The week can change while list mode is showing (Now, the quick
            // calendar); the onChange below is not installed then.
            showFocusedWeekInCircularTimeline()
        }
        .onChange(of: focusedWeekStart) { _, _ in
            showFocusedWeekInCircularTimeline()
        }
    }

    private func showFocusedWeekInCircularTimeline() {
        guard circularBaseWeekStart != nil else { return }
        let requested = circularLogicalIndex(for: focusedWeekStart)
        guard requested != circularSettledAnchor else { return }
        navigateCircularTimeline(to: focusedWeekStart)
    }

    private var circularTimelinePages: [CircularWeekPageBands] {
        let liveIndices = CircularWeekCarouselPolicy.liveIndices(
            center: circularWindowCenter
        )
        let pages = liveIndices.map { logicalIndex in
            let week = circularWorkingSet.value(for: logicalIndex)
                ?? emptyLogicalWeek(logicalIndex)
            return makeWeekTimelinePage(for: week, logicalIndex: logicalIndex)
        }
        let alignedLayouts = WeekHeaderBandLayoutPolicy
            .normalizedForSimultaneousDisplay(
                pages.map(\.unnormalizedHeaderBandLayout)
            )

        return pages.enumerated().map { offset, page in
            let logicalIndex = liveIndices[offset]
            let contentToken = circularWorkingSet.value(for: logicalIndex) == nil
                ? 0
                : circularPageRevisions[logicalIndex, default: 1]
            return page
                .normalizedHeaderBands(to: alignedLayouts[offset])
                .circularPageBands(contentToken: contentToken)
        }
    }

    private func circularPageBands(
        for week: WeekTimelineBufferWeek,
        logicalIndex: Int
    ) -> CircularWeekPageBands {
        makeWeekTimelinePage(for: week, logicalIndex: logicalIndex)
            .circularPageBands(
                contentToken: circularWorkingSet.value(for: logicalIndex) == nil
                    ? 0
                    : circularPageRevisions[logicalIndex, default: 1]
            )
    }

    private func makeWeekTimelinePage(
        for week: WeekTimelineBufferWeek,
        logicalIndex: Int
    ) -> WeekTimelinePage {
        WeekTimelinePage(
            weeks: [week],
            calendar: calendar,
            logicalIndex: logicalIndex,
            sessionInteraction: sessionInteraction,
            actualSelection: actualSelection,
            onCreateEntry: onCreateEntry,
            onSelectItem: selectTimelineItem,
            onSelectDate: onSelectDate,
            onToggleDeadlineCompletion: store.toggleDeadlineCompletion,
            onSelectDeadline: { selectedDeadline = $0 },
            onAddTinyTask: { date in
                newTinyTaskDate = calendar.startOfDay(for: date)
                isShowingNewTinyTask = true
            },
            onToggleTinyTask: { store.toggleTinyTaskCompleted(id: $0.id) },
            onEditTinyTask: { editingTinyTask = TinyTaskEditTarget(task: $0) },
            onDeleteTinyTask: { store.deleteTinyTask(id: $0.id) }
        )
    }

    private func emptyLogicalWeek(_ logicalIndex: Int) -> WeekTimelineBufferWeek {
        let start = logicalWeekStart(for: logicalIndex) ?? focusedWeekStart
        return WeekTimelineBufferWeek(
            start: start,
            days: dates(inWeekStarting: start).map { date in
                WeekTimelineDay(
                    date: date,
                    allDayEvents: [],
                    items: [],
                    deadlines: [],
                    highImportanceMemos: [],
                    tinyTasks: []
                )
            }
        )
    }

    private var weekListContent: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(focusedWeekDates, id: \.self) { date in
                    dayCard(for: date)
                }
            }
            .padding()
        }
    }

    private var focusedWeekStart: Date {
        MondayFirstWeekPolicy.weekStart(
            containing: anchorDate,
            calendar: calendar
        )
    }

    private var focusedWeekDates: [Date] {
        dates(inWeekStarting: focusedWeekStart)
    }

    private func makeWeeks(weekStarts: [Date]) -> [WeekTimelineBufferWeek] {
        guard let first = weekStarts.min(),
              let last = weekStarts.max(),
              let end = calendar.date(byAdding: .weekOfYear, value: 1, to: last)
        else {
            return []
        }
        let loadInterval = DateInterval(start: first, end: end)

        let scheduledOccurrences = store.scheduledEventOccurrencesForNormalTimeline(
            in: loadInterval,
            calendar: calendar
        )
        let actualSessions = store.actualSessions(in: loadInterval)
        let deadlineOccurrences = store.deadlineOccurrences(
            in: loadInterval,
            calendar: calendar
        )

        return weekStarts.map { start in
            WeekTimelineBufferWeek(
                start: start,
                days: dates(inWeekStarting: start).map { date in
                    makeWeekTimelineDay(
                        date,
                        scheduledOccurrences: scheduledOccurrences,
                        actualSessions: actualSessions,
                        deadlineOccurrences: deadlineOccurrences
                    )
                }
            )
        }
    }

    private func initializeCircularTimelineIfNeeded() {
        guard circularBaseWeekStart == nil else { return }
        let start = focusedWeekStart
        circularBaseWeekStart = start
        circularLogicalPosition = 0
        circularSettledAnchor = 0
        circularWindowCenter = 0
        guard let week = makeWeeks(weekStarts: [start]).first else { return }
        circularWorkingSet.replaceCenter(week, at: 0)
        circularPageRevisions[0, default: 0] &+= 1
        updateCircularMetrics(for: week, logicalIndex: 0)
        virtualViewportState.setVisibleLogicalIndices(Set([-1, 0, 1]))
        circularVerticalRequest = CircularWeekVerticalRequest(
            offset: 8 * 56,
            animated: false
        )
        circularContentVersion &+= 1
        // Ready both neighbours once the first week is on screen.
        DispatchQueue.main.async { loadCircularWindow() }
    }

    private func handleHorizontalIntent(_ direction: HorizontalWeekDirection) {
        guard let requested = circularWorkingSet.request(
            direction: direction,
            around: circularWindowCenter
        ) else { return }
        scheduleLogicalWeekLoad(requested)
    }

    private func handleCircularPositionChanged(_ position: CGFloat) {
        circularLogicalPosition = position
        let semanticAnchor = Int(position.rounded())
        if semanticAnchor != circularSettledAnchor {
            circularSettledAnchor = semanticAnchor
            if let start = logicalWeekStart(for: semanticAnchor) {
                anchorDate = start
            }
        }
        // An ordinary swipe keeps its three pages; only a glide that runs
        // past them moves the window mid-motion.
        moveCircularWindow(to: CircularWeekCarouselPolicy.windowCenter(
            current: circularWindowCenter, position: position, settled: false
        ))
    }

    private func handleCircularSettled(_ position: CGFloat) {
        handleCircularPositionChanged(position)
        let center = CircularWeekCarouselPolicy.windowCenter(
            current: circularWindowCenter, position: position, settled: true
        )
        guard center != circularWindowCenter else { return }
        // Let the landing frame show first, then ready the new spare page.
        DispatchQueue.main.async {
            guard Int(circularLogicalPosition.rounded()) == center else { return }
            moveCircularWindow(to: center)
        }
    }

    /// Centres the three live pages on `center`, reading every missing week
    /// in one go before the pages change, so a new page is drawn once with
    /// its content instead of first blank and then again.
    private func moveCircularWindow(to center: Int) {
        guard center != circularWindowCenter else { return }
        circularWindowCenter = center
        loadCircularWindow()
        virtualViewportState.setVisibleLogicalIndices(
            Set(CircularWeekCarouselPolicy.liveIndices(center: center))
        )
    }

    /// Reads the live weeks that are not loaded yet and drops the rest.
    private func loadCircularWindow() {
        let center = circularWindowCenter
        let missing = CircularWeekCarouselPolicy.liveIndices(center: center)
            .filter { circularWorkingSet.value(for: $0) == nil }
        let starts = missing.compactMap(logicalWeekStart(for:))
        guard !missing.isEmpty, starts.count == missing.count else { return }
        let weeks = makeWeeks(weekStarts: starts)
        guard weeks.count == missing.count else { return }
        for (index, week) in zip(missing, weeks) {
            circularWorkingSet.insert(week, for: index, around: center)
            circularPageRevisions[index, default: 0] &+= 1
            updateCircularMetrics(for: week, logicalIndex: index)
        }
        circularPageRevisions = circularPageRevisions.filter {
            circularWorkingSet.values[$0.key] != nil
        }
        circularContentVersion &+= 1
    }

    private func scheduleLogicalWeekLoad(_ logicalIndex: Int) {
        guard circularWorkingSet.value(for: logicalIndex) == nil,
              !circularPendingLoads.contains(logicalIndex) else { return }
        circularPendingLoads.insert(logicalIndex)
        DispatchQueue.main.async {
            loadLogicalWeek(logicalIndex, around: circularWindowCenter)
            circularPendingLoads.remove(logicalIndex)
        }
    }

    private func loadLogicalWeek(_ logicalIndex: Int, around anchor: Int) {
        // A week outside the live window would be dropped right away.
        guard abs(logicalIndex - anchor) <= 1,
              circularWorkingSet.value(for: logicalIndex) == nil,
              let start = logicalWeekStart(for: logicalIndex),
              let week = makeWeeks(weekStarts: [start]).first else { return }
        circularWorkingSet.insert(week, for: logicalIndex, around: anchor)
        circularPageRevisions[logicalIndex, default: 0] &+= 1
        circularPageRevisions = circularPageRevisions.filter {
            circularWorkingSet.values[$0.key] != nil
        }
        updateCircularMetrics(for: week, logicalIndex: logicalIndex)
        circularContentVersion &+= 1
    }

    private func refreshCircularWorkingSet() {
        let indices = circularWorkingSet.values.keys.sorted()
        guard !indices.isEmpty else { return }
        let starts = indices.compactMap(logicalWeekStart(for:))
        guard starts.count == indices.count else { return }
        let weeks = makeWeeks(weekStarts: starts)
        guard weeks.count == indices.count else { return }

        let anchor = circularWindowCenter
        let refreshed = Dictionary(uniqueKeysWithValues: zip(indices, weeks))
        var replacement = CircularWeekWorkingSet<WeekTimelineBufferWeek>()
        if let center = refreshed[anchor] {
            replacement.replaceCenter(center, at: anchor)
        } else if let firstIndex = indices.first,
                  let first = refreshed[firstIndex] {
            replacement.replaceCenter(first, at: firstIndex)
        }
        for index in indices where index != anchor {
            if let week = refreshed[index] {
                replacement.insert(week, for: index, around: anchor)
            }
        }
        circularWorkingSet = replacement
        for index in indices {
            circularPageRevisions[index, default: 0] &+= 1
        }
        circularPageRevisions = circularPageRevisions.filter {
            circularWorkingSet.values[$0.key] != nil
        }
        for (index, week) in refreshed {
            updateCircularMetrics(for: week, logicalIndex: index)
        }
        circularContentVersion &+= 1
    }

    private func navigateCircularTimeline(
        to weekStart: Date,
        verticalHour: Int? = nil
    ) {
        if circularBaseWeekStart == nil {
            circularBaseWeekStart = focusedWeekStart
        }
        let logicalIndex = circularLogicalIndex(for: weekStart)
        guard let week = makeWeeks(weekStarts: [weekStart]).first else { return }
        circularWorkingSet.replaceCenter(week, at: logicalIndex)
        circularPageRevisions = [
            logicalIndex: circularPageRevisions[logicalIndex, default: 0] + 1
        ]
        circularLogicalPosition = CGFloat(logicalIndex)
        circularSettledAnchor = logicalIndex
        circularWindowCenter = logicalIndex
        updateCircularMetrics(for: week, logicalIndex: logicalIndex)
        virtualViewportState.setVisibleLogicalIndices(
            Set([logicalIndex - 1, logicalIndex, logicalIndex + 1])
        )
        if let verticalHour {
            circularVerticalRequest = CircularWeekVerticalRequest(
                offset: CGFloat(min(max(verticalHour, 0), 23)) * 56,
                animated: true
            )
        }
        circularContentVersion &+= 1
        DispatchQueue.main.async { loadCircularWindow() }
    }

    private func updateCircularMetrics(
        for week: WeekTimelineBufferWeek,
        logicalIndex: Int
    ) {
        let bands = circularPageBands(for: week, logicalIndex: logicalIndex)
        virtualViewportState.updateMetrics(
            logicalIndex: logicalIndex,
            header: bands.headerHeight,
            headerSurface: bands.headerSurfaceHeight ?? bands.headerHeight,
            footer: bands.footerHeight
        )
    }

    private func logicalWeekStart(for logicalIndex: Int) -> Date? {
        let base = circularBaseWeekStart ?? focusedWeekStart
        return calendar.date(
            byAdding: .weekOfYear,
            value: logicalIndex,
            to: base
        ).map { MondayFirstWeekPolicy.weekStart(containing: $0, calendar: calendar) }
    }

    private func circularLogicalIndex(for weekStart: Date) -> Int {
        let base = circularBaseWeekStart ?? focusedWeekStart
        return calendar.dateComponents(
            [.weekOfYear],
            from: base,
            to: weekStart
        ).weekOfYear ?? 0
    }

    private func dates(inWeekStarting start: Date) -> [Date] {
        (0..<7).compactMap { dayOffset in
            calendar.date(byAdding: .day, value: dayOffset, to: start).map {
                calendar.startOfDay(for: $0)
            }
        }
    }

    private func makeWeekTimelineDay(
        _ date: Date,
        scheduledOccurrences: [ScheduledEventOccurrence],
        actualSessions: [ActualSession],
        deadlineOccurrences: [DeadlineOccurrence]
    ) -> WeekTimelineDay {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return WeekTimelineDay(
                date: date,
                allDayEvents: [],
                items: [],
                deadlines: [],
                highImportanceMemos: [],
                tinyTasks: store.tinyTasks
            )
        }

        let scheduledForDay = actualSelection == nil ? scheduledOccurrences.filter {
            $0.occurrenceStartTime < dayInterval.end
                && $0.occurrenceEndTime > dayInterval.start
        } : []
        let actualForDay = actualSessions.filter {
            $0.startTime < dayInterval.end && $0.endTime > dayInterval.start
        }
        let deadlinesForDay = deadlineOccurrences
            .filter { dayInterval.contains($0.occurrenceDueDate) }
            .map(\.displayDeadline)

        return WeekTimelineDay(
            date: date,
            allDayEvents: scheduledForDay.filter(\.event.isAllDay),
            items: timelineItems(
                scheduledOccurrences: scheduledForDay.filter { !$0.event.isAllDay },
                actualSessions: actualForDay
            ),
            deadlines: actualSelection == nil ? deadlinesForDay : [],
            highImportanceMemos: actualSelection == nil ? highImportanceMemos(for: date) : [],
            tinyTasks: actualSelection == nil ? store.tinyTasks : []
        )
    }

    private var weekRangeTitle: String {
        guard let weekEndDay = calendar.date(byAdding: .day, value: 6, to: focusedWeekStart) else {
            return DateFormatting.weekMonthTitle(
                from: focusedWeekStart,
                through: focusedWeekStart,
                calendar: calendar
            )
        }

        return DateFormatting.weekMonthTitle(
            from: focusedWeekStart,
            through: weekEndDay,
            calendar: calendar
        )
    }

    private func dayCard(for date: Date) -> some View {
        let items = timelineItems(for: date)
        let deadlines = store.deadlines(overlapping: date, calendar: calendar)
        let incompleteDeadlines = deadlines.filter { !$0.isCompleted }
        let importantMemos = highImportanceMemos(for: date)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button {
                    onSelectDate(date)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(weekdayTitle(date))
                            .font(AppTypography.dateHeader(.headline))

                        Text(shortDateTitle(date))
                            .font(AppTypography.dateHeader(.subheadline))
                            .foregroundStyle(.secondary)

                        if calendar.isDateInToday(date) {
                            Text("Today")
                                .font(AppTypography.text(.caption, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.blue.opacity(0.12), in: Capsule())
                                .foregroundStyle(.blue)
                        }

                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens this day in Day view")

                Button("Add") {
                    logDefaultEntry(on: date)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if !importantMemos.isEmpty {
                weekListHighImportanceSection(importantMemos)
            }

            if !allDayOccurrences(for: date).isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(allDayOccurrences(for: date)) { occurrence in
                        AllDayScheduledEventRowView(
                            title: occurrence.event.title,
                            category: occurrence.event.category,
                            onTap: {
                                selectTimelineItem(selectedItem(for: occurrence))
                            }
                        )
                    }
                }

                Divider()
            }

            if !incompleteDeadlines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    CompactDeadlineListView(
                        deadlines: incompleteDeadlines,
                        maxVisibleIncomplete: 3,
                        showsMetadata: false,
                        rowHeight: 22,
                        isShowingAllIncomplete: weekListExpandedIncompleteBinding(for: date),
                        isShowingFinished: .constant(false),
                        onToggleCompletion: { deadline in
                            store.toggleDeadlineCompletion(deadline)
                        },
                        onEdit: { deadline in
                            selectedDeadline = deadline
                        }
                    )
                }

                Divider()
            }

            if !incompleteDeadlines.isEmpty {
                Text("Events")
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            if items.isEmpty {
                Text("No events yet")
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(items) { item in
                        Button {
                            selectTimelineItem(item.selection)
                        } label: {
                            timelineRow(item)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func weekListHighImportanceSection(_ memos: [PersistedTinyTaskItem]) -> some View {
        let visibleMemos = Array(memos.prefix(2))
        let hiddenCount = max(0, memos.count - visibleMemos.count)

        return VStack(alignment: .leading, spacing: 5) {
            ForEach(visibleMemos, id: \.id) { memo in
                HighImportanceMemoChipView(
                    memo: memo,
                    onToggle: {
                        store.toggleTinyTaskCompleted(id: memo.id)
                    },
                    onEdit: {
                        editingTinyTask = TinyTaskEditTarget(task: memo)
                    },
                    onDelete: {
                        store.deleteTinyTask(id: memo.id)
                    }
                )
                .fixedSize(horizontal: false, vertical: true)
            }

            if hiddenCount > 0 {
                Text("+\(hiddenCount) more")
                    .font(AppTypography.text(.caption, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 18)
            }
        }
    }

    private func logDefaultEntry(on date: Date) {
        let dayStart = calendar.startOfDay(for: date)
        guard let startTime = calendar.date(
            bySettingHour: 9,
            minute: 0,
            second: 0,
            of: dayStart
        ),
              let endTime = calendar.date(byAdding: .hour, value: 1, to: startTime)
        else {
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

    private func timelineRow(_ item: WeekTimelineItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(item.startTime.formatted(.dateTime.hour().minute()))
                .font(AppTypography.number(.subheadline))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 56, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(CategoryNameFormatting.title(item.title, categoryName: item.category.name))
                    .font(AppTypography.text(.subheadline, weight: .medium))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(item.category.displayName)

                    Text(item.kind.title)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(item.kind == .actual ? .green.opacity(0.12) : .blue.opacity(0.12), in: Capsule())
                        .foregroundStyle(item.kind == .actual ? .green : .blue)
                }
                .font(AppTypography.text(.caption))
                .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    private func timelineItems(for date: Date) -> [WeekTimelineItem] {
        timelineItems(
            scheduledOccurrences: store.timedScheduledEventOccurrencesForNormalTimeline(
                on: date,
                calendar: calendar
            ),
            actualSessions: store.actualSessions(on: date, calendar: calendar)
        )
    }

    private func timelineItems(
        scheduledOccurrences: [ScheduledEventOccurrence],
        actualSessions: [ActualSession]
    ) -> [WeekTimelineItem] {
        let scheduled = scheduledOccurrences.map { occurrence in
            let event = occurrence.event
            return WeekTimelineItem(
                id: occurrence.id,
                kind: .scheduled,
                title: event.title,
                category: event.category,
                startTime: occurrence.occurrenceStartTime,
                endTime: occurrence.occurrenceEndTime,
                locationName: event.locationName,
                linkedKind: LinkedTimeBlockItemKind(rawValue: event.linkedTaskKindRaw ?? ""),
                linkedTaskId: event.linkedTaskId,
                linkedTaskTitleSnapshot: event.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: event.linkedTaskCategoryNameSnapshot,
                linkedDisplayMetadata: linkedDisplayMetadata(
                    kind: LinkedTimeBlockItemKind(rawValue: event.linkedTaskKindRaw ?? ""),
                    id: event.linkedTaskId,
                    titleSnapshot: event.linkedTaskTitleSnapshot,
                    categoryNameSnapshot: event.linkedTaskCategoryNameSnapshot,
                    fallbackCategory: event.category
                ),
                selection: .scheduledEvent(
                    event.id,
                    occurrence: ScheduledOccurrenceContext(
                        startTime: occurrence.occurrenceStartTime,
                        endTime: occurrence.occurrenceEndTime
                    )
                )
            )
        }

        let actual = actualSessions.map { session in
            WeekTimelineItem(
                id: "actual-\(session.id)",
                kind: .actual,
                title: session.title,
                category: session.category,
                startTime: session.startTime,
                endTime: session.endTime,
                locationName: session.locationName,
                linkedKind: LinkedTimeBlockItemKind(rawValue: session.linkedTaskKindRaw ?? ""),
                linkedTaskId: session.linkedTaskId,
                linkedTaskTitleSnapshot: session.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: session.linkedTaskCategoryNameSnapshot,
                linkedDisplayMetadata: linkedDisplayMetadata(
                    kind: LinkedTimeBlockItemKind(rawValue: session.linkedTaskKindRaw ?? ""),
                    id: session.linkedTaskId,
                    titleSnapshot: session.linkedTaskTitleSnapshot,
                    categoryNameSnapshot: session.linkedTaskCategoryNameSnapshot,
                    fallbackCategory: session.category
                ),
                selection: .actualSession(session.id),
                offTask: session.offTask
            )
        }

        return (scheduled + actual).sorted {
            if $0.startTime == $1.startTime {
                return $0.endTime < $1.endTime
            }

            return $0.startTime < $1.startTime
        }
    }

    private func linkedDisplayMetadata(
        kind: LinkedTimeBlockItemKind?,
        id: String?,
        titleSnapshot: String?,
        categoryNameSnapshot: String?,
        fallbackCategory: LifeCategory
    ) -> LinkedTaskDisplayMetadata? {
        LinkedTaskDisplayResolver.metadata(
            kind: kind,
            id: id,
            titleSnapshot: titleSnapshot,
            categoryNameSnapshot: categoryNameSnapshot,
            personalTaskItems: personalTaskItems,
            lifeCategories: store.categories,
            fallbackCategory: fallbackCategory
        )
    }

    private func allDayOccurrences(for date: Date) -> [ScheduledEventOccurrence] {
        store.allDayScheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar)
    }

    private func highImportanceMemos(for date: Date) -> [PersistedTinyTaskItem] {
        TinyTaskPresentation.highImportanceTasks(
            from: store.tinyTasks,
            for: date,
            calendar: calendar,
            allowNoDateOnPastDays: false
        )
    }

    private func selectedItem(for occurrence: ScheduledEventOccurrence) -> SelectedTimelineItem {
        .scheduledEvent(
            occurrence.event.id,
            occurrence: ScheduledOccurrenceContext(
                startTime: occurrence.occurrenceStartTime,
                endTime: occurrence.occurrenceEndTime
            )
        )
    }

    private var displayModeToggleTitle: String {
        switch displayMode {
        case .list:
            return "Timeline"
        case .timeline:
            return "List"
        }
    }

    private func toggleDisplayMode() {
        switch displayMode {
        case .list:
            displayMode = .timeline
        case .timeline:
            displayMode = .list
        }
    }

    private func weekdayTitle(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated))
    }

    private func shortDateTitle(_ date: Date) -> String {
        DateFormatting.dayNumberTitle(date, calendar: calendar)
    }

    private func weekListExpandedIncompleteBinding(for date: Date) -> Binding<Bool> {
        let dayKey = normalizedDayKey(for: date)
        return Binding {
            expandedWeekListDeadlineDays.contains(dayKey)
        } set: { isExpanded in
            if isExpanded {
                expandedWeekListDeadlineDays.insert(dayKey)
            } else {
                expandedWeekListDeadlineDays.remove(dayKey)
            }
        }
    }

    private func normalizedDayKey(for date: Date) -> Date {
        calendar.startOfDay(for: date)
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

    private func selectTimelineItem(_ item: SelectedTimelineItem) {
        if let actualSelection, case let .actualSession(id) = item {
            actualSelection.toggle(id)
            return
        }
        selectedDetailItem = item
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

private enum WeekDisplayMode: String, CaseIterable, Identifiable {
    case list = "List"
    case timeline = "Timeline"

    var id: Self {
        self
    }
}

private enum WeekTimelinePagePresentation {
    case headerBand
    case bodyBand
    case footerBand
}

private struct WeekTimelinePage: View {
    @Environment(\.colorScheme) private var systemColorScheme
    var weeks: [WeekTimelineBufferWeek]
    var calendar: Calendar
    var logicalIndex: Int
    var sessionInteraction: TimelineSessionInteraction
    var actualSelection: ActualCalendarSelection?
    var onCreateEntry: (TimelineAddRequest) -> Void
    var onSelectItem: (SelectedTimelineItem) -> Void
    var onSelectDate: (Date) -> Void
    var onToggleDeadlineCompletion: (DeadlineItem) -> Void
    var onSelectDeadline: (DeadlineItem) -> Void
    var onAddTinyTask: (Date) -> Void
    var onToggleTinyTask: (PersistedTinyTaskItem) -> Void
    var onEditTinyTask: (PersistedTinyTaskItem) -> Void
    var onDeleteTinyTask: (PersistedTinyTaskItem) -> Void
    var presentation: WeekTimelinePagePresentation = .headerBand
    var sharedHeaderBandLayout: WeekHeaderBandLayout? = nil
    @State private var collapsedDueDays: Set<Date> = []
    @State private var collapsedTinyDays: Set<Date> = []
    @State private var expandedTinyDays: Set<Date> = []
    @State private var pendingHideTinyIDs: Set<UUID> = []
    @State private var pendingHideTokens: [UUID: UUID] = [:]
    @State private var dragSelection: TimelineDragSelection?
    @AppStorage(CustomAppearancePreferences.sessionSurfaceStyleKey)
    private var sessionSurfaceStyleRawValue = SessionSurfaceStyle.clean.rawValue
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue
    @AppStorage(CustomAppearancePreferences.categoryThemeKey)
    private var categoryThemeRawValue = CategoryTheme.default.rawValue
    @AppStorage(CustomAppearancePreferences.temporalBackgroundChoiceKey)
    private var temporalBackgroundChoiceRawValue = TimelineTemporalBackgroundChoice.off.rawValue

    private let hourHeight: CGFloat = 56
    private let dayTitleHeaderHeight: CGFloat = 38
    private let highImportanceRowHeight = WeekHeaderChipLayoutPolicy.height(
        for: .highImportanceMemo
    )
    private let floatingItemRowSpacing: CGFloat = 2
    private let floatingItemVerticalPadding: CGFloat = 4
    private let maxVisibleHighImportanceMemos = 2
    private let allDayRowHeight = WeekHeaderChipLayoutPolicy.height(
        for: .allDayEvent
    )
    private let deadlineRowHeight: CGFloat = 18
    private let deadlineRowSpacing: CGFloat = 1
    private let deadlineInnerVerticalPadding: CGFloat = 4
    private let deadlineOuterVerticalPadding: CGFloat = 5
    private let tinyFooterOuterPadding: CGFloat = 6
    private let blockHorizontalPadding: CGFloat = 6
    private let blockColumnSpacing: CGFloat = 4
    private let nonCurrentWeekDefaultScrollHour = 8
    private let autoScrollBreathingRoomMinutes = 30

    private var totalHeight: CGFloat {
        24 * hourHeight
    }

    private var allDays: [WeekTimelineDay] {
        weeks.flatMap(\.days)
    }

    private var focusedDays: [WeekTimelineDay] {
        weeks.first?.days ?? []
    }

    private var deadlineHeaderHeight: CGFloat {
        deadlineHeaderHeight(rowCount: maxDeadlineHeaderRowCount)
    }

    private func deadlineHeaderHeight(rowCount: Int) -> CGFloat {
        guard rowCount > 0 else {
            return 0
        }

        return CGFloat(rowCount) * deadlineRowHeight
            + CGFloat(max(rowCount - 1, 0)) * deadlineRowSpacing
            + deadlineInnerVerticalPadding * 2
            + deadlineOuterVerticalPadding * 2
    }

    var unnormalizedHeaderBandLayout: WeekHeaderBandLayout {
        WeekHeaderBandLayoutPolicy.layout(
            dayTitleHeight: dayTitleHeaderHeight,
            highImportanceHeight: floatingItemHeaderHeight,
            allDayHeight: 0,
            floatingDeadlineHeight: deadlineHeaderHeight
        )
    }

    private var headerBandLayout: WeekHeaderBandLayout {
        sharedHeaderBandLayout ?? unnormalizedHeaderBandLayout
    }

    private var stickyHeaderHeight: CGFloat {
        headerBandLayout.totalHeight
    }

    private var floatingItemHeaderHeight: CGFloat {
        WeekHeaderFloatingItemLayoutPolicy.height(
            rowCount: maxFloatingItemHeaderRowCount,
            rowHeight: highImportanceRowHeight,
            rowSpacing: floatingItemRowSpacing,
            verticalPadding: floatingItemVerticalPadding
        )
    }

    private func dayHeaderBandLayout(for day: WeekTimelineDay) -> WeekHeaderBandLayout {
        WeekHeaderBandLayoutPolicy.layout(
            dayTitleHeight: dayTitleHeaderHeight,
            highImportanceHeight: WeekHeaderFloatingItemLayoutPolicy.height(
                rowCount: floatingItemRowCount(for: day),
                rowHeight: highImportanceRowHeight,
                rowSpacing: floatingItemRowSpacing,
                verticalPadding: floatingItemVerticalPadding
            ),
            allDayHeight: 0,
            floatingDeadlineHeight: deadlineHeaderHeight(rowCount: deadlineDisplayRowCount(for: day))
        )
    }

    private var maxDeadlineHeaderRowCount: Int {
        allDays.map(deadlineDisplayRowCount).max() ?? 0
    }

    private var maxFloatingItemHeaderRowCount: Int {
        weeks.flatMap { allDayLayout(for: $0).rowCounts }.max() ?? 0
    }

    private func allDayLayout(for week: WeekTimelineBufferWeek) -> WeekAllDayLayout {
        WeekAllDayLayout.make(columns: week.days.map {
            WeekAllDayColumn(date: $0.date, memoRowCount: highImportanceDisplayRowCount(for: $0),
                             occurrences: $0.allDayEvents)
        }, calendar: calendar)
    }

    private func floatingItemRowCount(for day: WeekTimelineDay) -> Int {
        guard let week = weeks.first(where: { $0.days.contains(where: { $0.date == day.date }) }),
              let column = week.days.firstIndex(where: { $0.date == day.date }) else {
            return highImportanceDisplayRowCount(for: day)
        }
        return allDayLayout(for: week).rowCounts[column]
    }

    private var tinyFooterRowHeight: CGFloat {
        actualSelection == nil ? maxTinyFooterHeight + tinyFooterOuterPadding * 2 : 0
    }

    private var maxTinyFooterHeight: CGFloat {
        max(allDays.map(tinyFooterHeight).max() ?? 0, 30)
    }

    @ViewBuilder
    var body: some View {
        switch presentation {
        case .headerBand:
            headerBand
        case .bodyBand:
            bodyBand
        case .footerBand:
            footerBand
        }
    }

    private var headerBand: some View {
        GeometryReader { geometry in
            let dayColumnWidth = max(geometry.size.width / 7, 1)

            stickyWeekHeader(dayColumnWidth: dayColumnWidth)
                .frame(height: stickyHeaderHeight, alignment: .top)
        }
        .frame(height: stickyHeaderHeight)
    }

    private var bodyBand: some View {
        GeometryReader { geometry in
            let dayColumnWidth = max(geometry.size.width / 7, 1)

            TimelineView(.periodic(from: .now, by: 60)) { context in
                timelineBody(
                    currentTime: context.date,
                    dayColumnWidth: dayColumnWidth
                )
            }
        }
        .frame(height: totalHeight)
        .onChange(of: focusedDays.map(\.date)) { _, _ in dragSelection = nil }
        .onDisappear { dragSelection = nil }
    }

    private var footerBand: some View {
        GeometryReader { geometry in
            let dayColumnWidth = max(geometry.size.width / 7, 1)

            tinyFooterRow(dayColumnWidth: dayColumnWidth)
                .frame(height: tinyFooterRowHeight, alignment: .bottom)
        }
        .frame(height: tinyFooterRowHeight)
    }

    func circularPageBands(contentToken: Int = 0) -> CircularWeekPageBands {
        WeekTimelinePageBands.make(
            logicalIndex: logicalIndex,
            headerHeight: stickyHeaderHeight,
            // Every column shares the same time origin. Each day's own header
            // overlays that grid, instead of reserving a whole-week memo row.
            headerSurfaceHeight: dayTitleHeaderHeight,
            headerHitHeights: focusedDays.map { dayHeaderBandLayout(for: $0).totalHeight },
            bodyHeight: totalHeight,
            footerHeight: tinyFooterRowHeight,
            contentToken: contentToken,
            headerBand: { presented(as: .headerBand) },
            bodyBand: { presented(as: .bodyBand) },
            footerBand: { presented(as: .footerBand) }
        )
    }

    func normalizedHeaderBands(
        to layout: WeekHeaderBandLayout
    ) -> WeekTimelinePage {
        var copy = self
        copy.sharedHeaderBandLayout = layout
        return copy
    }

    private func presented(
        as presentation: WeekTimelinePagePresentation
    ) -> WeekTimelinePage {
        var copy = self
        copy.presentation = presentation
        return copy
    }

    private func stickyWeekHeader(dayColumnWidth: CGFloat) -> some View {
        let renderedWeekWidth = dayColumnWidth * 7

        return LazyHStack(alignment: .top, spacing: 0) {
                ForEach(weeks) { week in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(week.days) { day in
                            stickyDayHeader(day, width: dayColumnWidth)
                        }
                    }
                    .frame(width: renderedWeekWidth, alignment: .leading)
                    .overlay(alignment: .topLeading) {
                        allDayBands(for: week, dayColumnWidth: dayColumnWidth)
                    }
                    .id(week.start)
                }
        }
    }

    private func allDayBands(for week: WeekTimelineBufferWeek, dayColumnWidth: CGFloat) -> some View {
        let layout = allDayLayout(for: week)
        return ZStack(alignment: .topLeading) {
            ForEach(layout.spans) { span in
                let occurrence = span.occurrences[0]
                let rect = span.frame(columnWidth: dayColumnWidth, rowHeight: allDayRowHeight,
                    rowSpacing: floatingItemRowSpacing,
                    topInset: dayTitleHeaderHeight + floatingItemVerticalPadding, horizontalInset: 5)
                let background = floatingDeadlineBackgroundChoice(for: week.days[span.startColumn].date)
                AllDayScheduledEventRowView(title: occurrence.event.title, category: occurrence.event.category,
                    onTap: nil, onTapAtLocation: { location in
                        guard let selected = span.occurrence(atX: rect.minX + location.x,
                                                            columnWidth: dayColumnWidth) else { return }
                        onSelectItem(.scheduledEvent(selected.event.id,
                            occurrence: ScheduledOccurrenceContext(startTime: selected.occurrenceStartTime,
                                                                  endTime: selected.occurrenceEndTime)))
                    })
                    .frame(width: rect.width, height: rect.height)
                    .clipped()
                    .environment(\.colorScheme, background.calendarColorScheme ?? systemColorScheme)
                    .offset(x: rect.minX, y: rect.minY)
            }
        }
        .frame(width: dayColumnWidth * 7, height: stickyHeaderHeight, alignment: .topLeading)
    }

    private func timelineBody(
        currentTime: Date,
        dayColumnWidth: CGFloat
    ) -> some View {
        let renderedWeekWidth = dayColumnWidth * 7

        return LazyHStack(alignment: .top, spacing: 0) {
                ForEach(weeks) { week in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(week.days) { day in
                            dayColumn(
                                day,
                                currentTime: currentTime,
                                width: dayColumnWidth
                            )
                        }
                    }
                    .frame(width: renderedWeekWidth, alignment: .leading)
                }
        }
    }

    private func tinyFooterRow(dayColumnWidth: CGFloat) -> some View {
        let rowHeight = tinyFooterRowHeight
        let renderedWeekWidth = dayColumnWidth * 7

        return LazyHStack(alignment: .bottom, spacing: 0) {
                ForEach(weeks) { week in
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(week.days) { day in
                            let background = tinyFooterBackgroundChoice(for: day.date)
                            VStack {
                                Spacer(minLength: 0)

                                WeekTinyMiniFooterView(
                                    tasks: visibleTinyTasks(for: day),
                                    isCollapsed: isTinyFooterCollapsed(for: day.date),
                                    isShowingAllMemos: isTinyFooterExpanded(for: day.date),
                                    onToggleCollapsed: {
                                        toggleTinyFooter(for: day.date)
                                    },
                                    onToggleExpanded: {
                                        toggleTinyFooterExpanded(for: day.date)
                                    },
                                    onAdd: {
                                        onAddTinyTask(day.date)
                                    },
                                    onToggle: { task in
                                        toggleTinyTask(task)
                                    },
                                    onEdit: onEditTinyTask,
                                    onDelete: { task in
                                        clearPendingHide(for: task.id)
                                        onDeleteTinyTask(task)
                                    }
                                )
                                .environment(
                                    \.colorScheme,
                                    background.calendarColorScheme ?? systemColorScheme
                                )
                                .foregroundStyle(
                                    CalendarBackgroundPolicy.foregroundRGB(
                                        for: background,
                                        selectedBackground: selectedBackgroundChoice,
                                        temporalBackground: selectedTemporalBackgroundChoice
                                    )?.color ?? Color.primary
                                )
                            }
                            .padding(.bottom, tinyFooterOuterPadding)
                            .frame(width: dayColumnWidth, height: rowHeight, alignment: .bottom)
                        }
                    }
                    .frame(width: renderedWeekWidth, alignment: .leading)
                }
        }
        .frame(height: rowHeight, alignment: .bottom)
    }

    private func tinyFooterBackgroundChoice(for date: Date) -> AppBackgroundChoice {
        let endOfDay = calendar.dateInterval(of: .day, for: date)?.end ?? date
        return CalendarBackgroundPolicy.background(
            at: endOfDay,
            comparedTo: .now,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: selectedTemporalBackgroundChoice
        )
    }

    private func visibleTinyTasks(for day: WeekTimelineDay) -> [PersistedTinyTaskItem] {
        TinyTaskPresentation.dailyVisibleTasks(
            from: day.tinyTasks,
            for: day.date,
            pendingHideIDs: pendingHideTinyIDs,
            calendar: calendar,
            allowNoDateOnPastDays: false
        )
    }

    private func tinyFooterHeight(for day: WeekTimelineDay) -> CGFloat {
        let tasks = visibleTinyTasks(for: day)
        let maxVisibleRows = isTinyFooterExpanded(for: day.date) ? tasks.count : min(tasks.count, 3)
        let rowCount = isTinyFooterCollapsed(for: day.date) ? 0 : maxVisibleRows
        let hasMoreRow = !isTinyFooterCollapsed(for: day.date) && !isTinyFooterExpanded(for: day.date) && tasks.count > 3

        return 30
            + CGFloat(rowCount) * 16
            + (hasMoreRow ? 14 : 0)
    }

    private func isTinyFooterCollapsed(for date: Date) -> Bool {
        collapsedTinyDays.contains(normalizedDayKey(for: date))
    }

    private func isTinyFooterExpanded(for date: Date) -> Bool {
        expandedTinyDays.contains(normalizedDayKey(for: date))
    }

    private func toggleTinyFooter(for date: Date) {
        let dayKey = normalizedDayKey(for: date)
        if collapsedTinyDays.contains(dayKey) {
            collapsedTinyDays.remove(dayKey)
        } else {
            collapsedTinyDays.insert(dayKey)
        }
    }

    private func toggleTinyFooterExpanded(for date: Date) {
        let dayKey = normalizedDayKey(for: date)
        if expandedTinyDays.contains(dayKey) {
            expandedTinyDays.remove(dayKey)
        } else {
            expandedTinyDays.insert(dayKey)
        }
    }

    private func toggleTinyTask(_ task: PersistedTinyTaskItem) {
        if task.completedAt == nil {
            let token = UUID()
            pendingHideTinyIDs.insert(task.id)
            pendingHideTokens[task.id] = token
            onToggleTinyTask(task)
            schedulePendingHide(for: task.id, token: token)
        } else {
            clearPendingHide(for: task.id)
            onToggleTinyTask(task)
        }
    }

    private func schedulePendingHide(for id: UUID, token: UUID) {
        DispatchQueue.main.asyncAfter(deadline: .now() + TinyTaskPresentation.completedHideDelay) {
            guard pendingHideTokens[id] == token else {
                return
            }

            clearPendingHide(for: id)
        }
    }

    private func clearPendingHide(for id: UUID) {
        pendingHideTinyIDs.remove(id)
        pendingHideTokens[id] = nil
    }

    private func dayColumn(
        _ day: WeekTimelineDay,
        currentTime: Date,
        width: CGFloat
    ) -> some View {
        let items = positionedItems(for: day)
        #if os(macOS)
        let targets = sessionTargets(for: items, dayColumnWidth: width)
        #endif
        return ZStack(alignment: .topLeading) {
            TimelineTemporalBackgroundLayer(
                choice: selectedTemporalBackgroundChoice,
                pastFraction: TimelineTemporalBackgroundPolicy.pastFraction(
                    for: day.date,
                    comparedTo: currentTime,
                    calendar: calendar
                ),
                height: totalHeight
            )
            .frame(width: width, height: totalHeight)
            .allowsHitTesting(false)

            blankTimelineTapLayer(for: day.date, width: width)

            scrollAnchorMarkers(for: day.date, width: width)
                .allowsHitTesting(false)

            #if os(macOS)
            MacWeekHourGuideLines(day: day.date, calendar: calendar, currentTime: currentTime,
                hourHeight: hourHeight, background: selectedBackgroundChoice,
                temporalBackground: selectedTemporalBackgroundChoice)
                .frame(width: width, height: totalHeight + 1.25)
                .allowsHitTesting(false)
            #else
            hourGuideLines(for: day.date, currentTime: currentTime, width: width)
                .allowsHitTesting(false)
            #endif

            dragSelectionPreview(for: day.date, width: width)
                .allowsHitTesting(false)

            ForEach(items) { positionedItem in
                let blockWidth = blockWidth(for: positionedItem, dayColumnWidth: width)
                let visualHeight = weekTimelineVisualHeight(for: positionedItem)
                let hitTargetHeight = positionedItem.item.kind == .actual
                    ? TimelineSessionHitArea.height(visualHeight: visualHeight, hourHeight: hourHeight)
                    : visualHeight
                let surfaceBackgrounds = timelineBackgroundChoices(
                    from: positionedItem.visibleStart,
                    to: positionedItem.visibleEnd,
                    comparedTo: currentTime
                )
                let sessionForegroundRGB = surfaceBackgrounds.first.flatMap { textBackground in
                    CalendarBackgroundPolicy.foregroundRGB(
                        for: textBackground,
                        selectedBackground: selectedBackgroundChoice,
                        temporalBackground: selectedTemporalBackgroundChoice
                    )
                }

                ZStack(alignment: .top) {
                    Color.clear
                        .frame(width: blockWidth, height: hitTargetHeight)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onSelectItem(positionedItem.item.selection)
                        }

                    WeekColumnTimelineBlock(
                        positionedItem: positionedItem,
                        sessionSurfaceStyleRawValue: sessionSurfaceStyleRawValue,
                        backgroundChoiceRawValue: surfaceBackgrounds.first?.rawValue
                            ?? AppBackgroundChoice.system.rawValue,
                        alternateBackgroundChoiceRawValue: surfaceBackgrounds.dropFirst().first?.rawValue,
                        sessionForegroundRGBOverride: sessionForegroundRGB,
                        categoryThemeRawValue: categoryThemeRawValue,
                        onTap: {
                            onSelectItem(positionedItem.item.selection)
                        }
                    )
                    .equatable()
                    .frame(
                        width: blockWidth,
                        height: visualHeight,
                        alignment: .topLeading
                    )
                }
                .frame(
                    width: blockWidth,
                    height: hitTargetHeight,
                    alignment: .topLeading
                )
                #if os(iOS)
                // iOS keeps one native view per session; macOS uses one per
                // day column (timelineSessionDragLayer below).
                .timelineSessionDrag(positionedItem.item.sessionReference, interaction: sessionInteraction, day: day.date, originY: positionedItem.y, visibleStart: positionedItem.visibleStart, hourHeight: hourHeight, calendar: calendar, isEnabled: actualSelection == nil, onTap: { onSelectItem(positionedItem.item.selection) })
                #endif
                .overlay { ActualSelectionMark(selection: actualSelection, actualID: positionedItem.item.sessionReference.sourceID) }
                .accessibilityElement(children: .ignore)
                #if os(macOS)
                .accessibilityHint(actualSelection == nil ? "Drag to move; drop onto a different session type to link" : "")
                #endif
                .accessibilityLabel("\(CategoryNameFormatting.title(positionedItem.item.title, categoryName: positionedItem.item.category.name)), \(DateFormatting.sessionTimeRange(from: positionedItem.item.startTime, to: positionedItem.item.endTime, calendar: calendar))")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onSelectItem(positionedItem.item.selection) }
                .offset(
                    x: blockXOffset(
                        for: positionedItem,
                        dayColumnWidth: width
                    ),
                    y: positionedItem.y
                )
            }

            #if os(macOS)
            TimelineSessionLayerHighlight(interaction: sessionInteraction, targets: targets)
            #endif

            nowIndicator(for: day.date, currentTime: currentTime, width: width)
                .allowsHitTesting(false)
            TimelineSessionDragPreview(interaction: sessionInteraction, day: day.date, width: width, hourHeight: hourHeight, calendar: calendar)
        }
        .frame(width: width, height: totalHeight, alignment: .topLeading)
        #if os(macOS)
        .timelineSessionDragLayer(
            targets,
            interaction: sessionInteraction,
            day: day.date,
            hourHeight: hourHeight,
            calendar: calendar,
            isEnabled: actualSelection == nil,
            onTap: { reference in
                if let item = items.first(where: { $0.item.sessionReference.id == reference.id }) {
                    onSelectItem(item.item.selection)
                }
            }
        )
        #else
        .timelineSessionDrop(interaction: sessionInteraction, day: day.date, hourHeight: hourHeight, calendar: calendar)
        #endif
        .overlay(alignment: .trailing) {
            timelineVerticalGridLine(for: day.date, currentTime: currentTime)
                .frame(width: 1.25, height: totalHeight)
        }
    }

    #if os(macOS)
    /// Where each session's hit area sits in the day column, matching the
    /// frames and offsets the blocks are drawn with.
    private func sessionTargets(
        for items: [WeekColumnPositionedItem],
        dayColumnWidth width: CGFloat
    ) -> [TimelineSessionTarget] {
        items.map { positionedItem in
            let visualHeight = weekTimelineVisualHeight(for: positionedItem)
            let hitTargetHeight = positionedItem.item.kind == .actual
                ? TimelineSessionHitArea.height(visualHeight: visualHeight, hourHeight: hourHeight)
                : visualHeight
            return TimelineSessionTarget(
                reference: positionedItem.item.sessionReference,
                frame: CGRect(
                    x: blockXOffset(for: positionedItem, dayColumnWidth: width),
                    y: positionedItem.y,
                    width: blockWidth(for: positionedItem, dayColumnWidth: width),
                    height: hitTargetHeight
                ),
                visibleStart: positionedItem.visibleStart
            )
        }
    }
    #endif

    private var selectedTemporalBackgroundChoice: TimelineTemporalBackgroundChoice {
        selectedBackgroundChoice == .system
            ? TimelineTemporalBackgroundChoice.resolved(rawValue: temporalBackgroundChoiceRawValue)
            : .off
    }

    private var selectedBackgroundChoice: AppBackgroundChoice {
        AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue)
    }

    private func timelineBackgroundChoices(
        from start: Date,
        to end: Date,
        comparedTo now: Date
    ) -> [AppBackgroundChoice] {
        CalendarBackgroundPolicy.sessionTextBackgrounds(
            from: start,
            to: end,
            comparedTo: now,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: selectedTemporalBackgroundChoice
        )
    }

    @ViewBuilder
    private func timelineVerticalGridLine(for date: Date, currentTime: Date) -> some View {
        if selectedBackgroundChoice == .system,
           let past = selectedTemporalBackgroundChoice.pastBackground,
           let future = selectedTemporalBackgroundChoice.futureBackground {
            let fraction = TimelineTemporalBackgroundPolicy.pastFraction(
                for: date,
                comparedTo: currentTime,
                calendar: calendar
            )
            VStack(spacing: 0) {
                (CalendarBackgroundPolicy.foregroundRGB(
                    for: past,
                    selectedBackground: selectedBackgroundChoice,
                    temporalBackground: selectedTemporalBackgroundChoice
                )?.color ?? Color.secondary)
                    .opacity(0.22)
                    .frame(height: totalHeight * fraction)
                (CalendarBackgroundPolicy.foregroundRGB(
                    for: future,
                    selectedBackground: selectedBackgroundChoice,
                    temporalBackground: selectedTemporalBackgroundChoice
                )?.color ?? Color.secondary)
                    .opacity(0.22)
                    .frame(height: totalHeight * (1 - fraction))
            }
        } else {
            (selectedBackgroundChoice.resolvedForegroundColor ?? Color.secondary)
                .opacity(0.22)
        }
    }

    @ViewBuilder
    private func nowIndicator(
        for date: Date,
        currentTime: Date,
        width: CGFloat
    ) -> some View {
        if calendar.isDate(date, inSameDayAs: currentTime),
           let dayInterval = calendar.dateInterval(of: .day, for: date) {
            let y = yPosition(for: currentTime, in: dayInterval)

            ContinuousNowIndicator(time: DateFormatting.clockTime24Hour(currentTime, calendar: calendar), digitScale: 0.68)
                .frame(width: max(width - 8, 1))
                .offset(x: 4, y: y - ContinuousNowIndicator.baseline)
            .accessibilityLabel(
                "Current time \(DateFormatting.clockTime24Hour(currentTime, calendar: calendar))"
            )
        }
    }

    private func scrollAnchorMarkers(for date: Date, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Color.clear
                    .frame(width: width, height: hourHeight)
                    .id(
                        WeekTimelineScrollTarget(
                            day: calendar.startOfDay(for: date),
                            hour: hour
                        )
                    )
            }
        }
        .frame(width: width, height: totalHeight, alignment: .top)
    }

    private func scrollToCurrentTime(proxy: ScrollViewProxy) {
        let currentTime = Date()
        guard let today = focusedDays.first(where: {
            calendar.isDate($0.date, inSameDayAs: currentTime)
        }) else {
            return
        }

        let currentHour = calendar.component(.hour, from: currentTime)
        let targetHour = max(currentHour - 1, 0)
        let target = WeekTimelineScrollTarget(
            day: calendar.startOfDay(for: today.date),
            hour: targetHour
        )

        withAnimation(.easeInOut(duration: 0.25)) {
            proxy.scrollTo(target, anchor: .center)
        }
    }

    private func scrollToDefaultPosition(proxy: ScrollViewProxy) {
        if displayedWeekContainsToday {
            scrollToCurrentTime(proxy: proxy)
        } else {
            scrollToTimelineMinute(defaultTimelineTargetMinute(), proxy: proxy)
        }
    }

    private var displayedWeekContainsToday: Bool {
        focusedDays.contains { calendar.isDateInToday($0.date) }
    }

    private func defaultTimelineTargetMinute() -> Int {
        firstTimedBlockStartMinute() ?? nonCurrentWeekDefaultScrollHour * 60
    }

    private func firstTimedBlockStartMinute() -> Int? {
        focusedDays.compactMap { day -> Int? in
            guard let dayInterval = calendar.dateInterval(of: .day, for: day.date) else {
                return nil
            }

            return day.items.compactMap { item in
                visibleStartMinute(
                    startTime: item.startTime,
                    endTime: item.endTime,
                    in: dayInterval
                )
            }
            .min()
        }
        .min()
    }

    private func visibleStartMinute(
        startTime: Date,
        endTime: Date,
        in dayInterval: DateInterval
    ) -> Int? {
        let visibleStart = max(startTime, dayInterval.start)
        let visibleEnd = min(endTime, dayInterval.end)
        guard visibleEnd > visibleStart else {
            return nil
        }

        return calendar.dateComponents([.minute], from: dayInterval.start, to: visibleStart).minute
    }

    private func scrollToTimelineMinute(_ minute: Int, proxy: ScrollViewProxy) {
        guard let targetDay = focusedDays.first else {
            return
        }

        let adjustedMinute = max(minute - autoScrollBreathingRoomMinutes, 0)
        let targetHour = min(max(adjustedMinute / 60, 0), 23)
        let target = WeekTimelineScrollTarget(
            day: calendar.startOfDay(for: targetDay.date),
            hour: targetHour
        )

        withAnimation(.easeInOut(duration: 0.25)) {
            proxy.scrollTo(target, anchor: .center)
        }
    }

    private func blankTimelineTapLayer(for date: Date, width: CGFloat) -> some View {
        #if os(macOS)
        return MacTimelineCreationSurface(
            bottomOcclusion: tinyFooterRowHeight,
            onTap: { handleBlankTimelineTap(at: $0, on: date) },
            onChange: { startY, currentY in
                let selection = TimelineDragSelection(day: date, startY: startY,
                    currentY: currentY, hourHeight: hourHeight, calendar: calendar)
                if dragSelection != selection { dragSelection = selection }
            },
            onEnd: { startY, currentY in
                let selection = TimelineDragSelection(day: date, startY: startY,
                    currentY: currentY, hourHeight: hourHeight, calendar: calendar)
                dragSelection = nil
                guard let selection else { return }
                onCreateEntry(TimelineAddRequest(kind: .forStartTime(selection.startTime(calendar: calendar)),
                    startTime: selection.startTime(calendar: calendar), endTime: selection.endTime(calendar: calendar)))
            },
            onCancel: { dragSelection = nil }
        )
        .id(date)
        .frame(width: width, height: totalHeight)
        .accessibilityLabel("Add time block")
        #else
        return Rectangle()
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

        #endif
    }

    private func handleBlankTimelineTap(at yPosition: CGFloat, on date: Date) {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return
        }

        let clampedY = min(max(yPosition, 0), totalHeight)
        let rawMinutes = clampedY / hourHeight * 60
        let tappedDate = calendar.date(
            byAdding: .minute,
            value: Int(rawMinutes.rounded()),
            to: dayInterval.start
        ) ?? dayInterval.start
        let startTime = TimelineLayout.clampedEntryStartTime(
            tappedDate,
            on: date,
            calendar: calendar
        )
        let endTime = TimelineLayout.defaultEndTime(
            for: startTime,
            on: date,
            calendar: calendar
        )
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

    private func stickyDayHeader(_ day: WeekTimelineDay, width: CGFloat) -> some View {
        let dayLayout = dayHeaderBandLayout(for: day)
        let floatingHeight = dayLayout.surfaceHeight - dayTitleHeaderHeight
        let usesNarrowTitle = width < 64
        let dividerLayout = WeekHeaderVerticalDividerPolicy.layout(
            stickyHeaderHeight: stickyHeaderHeight,
            dayTitleHeaderHeight: dayTitleHeaderHeight
        )
        let dividerColor = Color.secondary.opacity(0.22)
        let weekday = day.date.formatted(
            .dateTime.weekday(usesNarrowTitle ? .narrow : .abbreviated)
        )

        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                Button {
                    onSelectDate(day.date)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: usesNarrowTitle ? 3 : 6) {
                        Text(weekday)
                            .font(usesNarrowTitle
                                ? AppTypography.dateHeader(size: 14, weight: .bold)
                                : AppTypography.dateHeader(.title3, weight: .semibold))

                        Text(DateFormatting.dayNumberTitle(day.date, calendar: calendar))
                            .font(usesNarrowTitle
                                ? AppTypography.dateHeader(size: 14, weight: .semibold)
                                : AppTypography.dateHeader(.body, weight: .medium))
                            .foregroundStyle(.secondary)

                        if calendar.isDateInToday(day.date) {
                            Circle()
                                .fill(.blue)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, usesNarrowTitle ? 2 : 4)
                    .frame(width: width, height: dayTitleHeaderHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens this day in Day view")
                .calendarHeaderSurface()

                if floatingHeight > 0 {
                    floatingItemHeaderRows(for: day)
                        .frame(
                            width: width,
                            height: floatingHeight,
                            alignment: .topLeading
                        )
                }
            }
            .frame(width: width, height: dayLayout.surfaceHeight, alignment: .top)

            floatingDeadlineBand(for: day, width: width, height: dayLayout.floatingDeadlineHeight)
        }
        .frame(width: width, height: stickyHeaderHeight, alignment: .top)
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [dividerColor.opacity(0), dividerColor],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: dividerLayout.fadeHeight)

                Rectangle()
                    .fill(dividerColor)
            }
            .frame(width: 1, height: dividerLayout.height, alignment: .top)
            .offset(y: dividerLayout.topOffset)
        }
    }

    private func floatingDeadlineBand(
        for day: WeekTimelineDay,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let background = floatingDeadlineBackgroundChoice(for: day.date)
        let foreground = CalendarBackgroundPolicy.foregroundRGB(
            for: background,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: selectedTemporalBackgroundChoice
        )?.color ?? Color.primary

        return ZStack(alignment: .topLeading) {
            if WeekHeaderBandLayoutPolicy.shouldShowFloatingDeadlineCard(
                visibleRowCount: deadlineDisplayRowCount(for: day)
            ) {
                deadlineHeaderRows(for: day)
                    .frame(
                        width: width - 8,
                        height: max(height - deadlineOuterVerticalPadding * 2, 0),
                        alignment: .topLeading
                    )
                    .background(
                        .thinMaterial,
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(.quaternary.opacity(0.7))
                    }
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                    .padding(.horizontal, 4)
                    .padding(.vertical, deadlineOuterVerticalPadding)
            }
        }
        .frame(
            width: width,
            height: height,
            alignment: .topLeading
        )
        .environment(\.colorScheme, background.calendarColorScheme ?? systemColorScheme)
        .foregroundStyle(foreground)
    }

    private func floatingDeadlineBackgroundChoice(for date: Date) -> AppBackgroundChoice {
        CalendarBackgroundPolicy.background(
            at: calendar.startOfDay(for: date),
            comparedTo: .now,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: selectedTemporalBackgroundChoice
        )
    }

    private func floatingItemHeaderRows(for day: WeekTimelineDay) -> some View {
        let visibleMemos = Array(day.highImportanceMemos.prefix(maxVisibleHighImportanceMemos))
        let hiddenCount = max(0, day.highImportanceMemos.count - visibleMemos.count)
        let background = floatingDeadlineBackgroundChoice(for: day.date)
        let foreground = CalendarBackgroundPolicy.foregroundRGB(
            for: background,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: selectedTemporalBackgroundChoice
        )?.color ?? Color.primary

        return VStack(alignment: .leading, spacing: floatingItemRowSpacing) {
            ForEach(visibleMemos, id: \.id) { memo in
                HighImportanceMemoChipView(
                    memo: memo,
                    isCompact: true,
                    foregroundColor: foreground,
                    onToggle: {
                        onToggleTinyTask(memo)
                    },
                    onEdit: {
                        onEditTinyTask(memo)
                    },
                    onDelete: {
                        onDeleteTinyTask(memo)
                    }
                )
                .frame(height: highImportanceRowHeight, alignment: .leading)
                .clipped()
            }

            if hiddenCount > 0 {
                Text("+\(hiddenCount)")
                    .font(AppTypography.text(.caption2, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 18)
                    .frame(height: highImportanceRowHeight, alignment: .leading)
            }

        }
        .padding(.horizontal, 5)
        .padding(.vertical, floatingItemVerticalPadding)
        .environment(\.colorScheme, background.calendarColorScheme ?? systemColorScheme)
    }

    private func highImportanceDisplayRowCount(for day: WeekTimelineDay) -> Int {
        guard !day.highImportanceMemos.isEmpty else {
            return 0
        }

        let visibleCount = min(day.highImportanceMemos.count, maxVisibleHighImportanceMemos)
        return visibleCount + (day.highImportanceMemos.count > maxVisibleHighImportanceMemos ? 1 : 0)
    }

    private func deadlineHeaderRows(for day: WeekTimelineDay) -> some View {
        let presentation = deadlinePresentation(for: day)
        let incompleteDeadlines = day.deadlines.filter { !$0.isCompleted }
        let visibleDeadlines = Array(
            incompleteDeadlines.prefix(presentation.visibleIncompleteCount)
        )

        return VStack(alignment: .leading, spacing: deadlineRowSpacing) {
            if !visibleDeadlines.isEmpty {
                if presentation.visibleIncompleteCount > 0 {
                    CompactDeadlineListView(
                        deadlines: visibleDeadlines,
                        maxVisibleIncomplete: visibleDeadlines.count,
                        showsMetadata: false,
                        rowHeight: deadlineRowHeight,
                        emphasizesOverdue: true,
                        isShowingIncomplete: true,
                        usesCompactDueSpacing: true,
                        showsHideFinishedAction: false,
                        isShowingAllIncomplete: .constant(true),
                        isShowingFinished: .constant(false),
                        onToggleCompletion: onToggleDeadlineCompletion,
                        onEdit: onSelectDeadline
                    )
                }
            }

            if presentation.showsChevron {
                Button {
                    toggleDueItems(for: day.date)
                } label: {
                    Image(
                        systemName: isDueItemsCollapsed(for: day.date)
                            ? "chevron.down"
                            : "chevron.up"
                    )
                    .font(AppTypography.text(.caption2, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(height: deadlineRowHeight)
                .accessibilityLabel(
                    isDueItemsCollapsed(for: day.date)
                        ? "Expand tasks"
                        : "Collapse tasks"
                )
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, deadlineInnerVerticalPadding)
    }

    private func deadlinePresentation(for day: WeekTimelineDay) -> WeekDeadlineHeaderPresentation {
        WeekDeadlineHeaderLayoutPolicy.presentation(
            completionStates: day.deadlines.map(\.isCompleted),
            isCollapsed: isDueItemsCollapsed(for: day.date)
        )
    }

    private func deadlineDisplayRowCount(for day: WeekTimelineDay) -> Int {
        deadlinePresentation(for: day).visibleRowCount
    }

    private func isDueItemsCollapsed(for date: Date) -> Bool {
        collapsedDueDays.contains(normalizedDayKey(for: date))
    }

    private func toggleDueItems(for date: Date) {
        let dayKey = normalizedDayKey(for: date)
        if collapsedDueDays.contains(dayKey) {
            collapsedDueDays.remove(dayKey)
        } else {
            collapsedDueDays.insert(dayKey)
        }
    }

    private func normalizedDayKey(for date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    private func hourGuideLines(for date: Date, currentTime: Date, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0...24, id: \.self) { hour in
                let moment = calendar.date(
                    byAdding: .hour,
                    value: hour,
                    to: calendar.startOfDay(for: date)
                ) ?? date
                let background = CalendarBackgroundPolicy.background(
                    at: moment,
                    comparedTo: currentTime,
                    selectedBackground: selectedBackgroundChoice,
                    temporalBackground: selectedTemporalBackgroundChoice
                )
                let foreground = CalendarBackgroundPolicy.foregroundRGB(
                    for: background,
                    selectedBackground: selectedBackgroundChoice,
                    temporalBackground: selectedTemporalBackgroundChoice
                )?.color ?? Color.secondary

                Rectangle()
                    .fill(foreground.opacity(hour == 0 || hour == 24 ? 0.3 : 0.12))
                    .frame(width: width, height: hour == 0 || hour == 24 ? 1.25 : 0.75)
                    .offset(y: CGFloat(hour) * hourHeight)
            }
        }
    }

    private func positionedItems(for day: WeekTimelineDay) -> [WeekColumnPositionedItem] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: day.date) else {
            return []
        }

        let visibleItems = day.items.compactMap { item -> WeekColumnVisibleItem? in
            let visibleStart = max(item.startTime, dayInterval.start)
            let visibleEnd = min(item.endTime, dayInterval.end)
            guard visibleEnd > visibleStart else {
                return nil
            }

            let y = yPosition(for: visibleStart, in: dayInterval)
            let endY = yPosition(for: visibleEnd, in: dayInterval)

            return WeekColumnVisibleItem(
                item: item,
                visibleStart: visibleStart,
                visibleEnd: visibleEnd,
                y: y,
                height: max(1, endY - y)
            )
        }

        return layoutVisibleItems(visibleItems)
    }

    private func layoutVisibleItems(_ items: [WeekColumnVisibleItem]) -> [WeekColumnPositionedItem] {
        let sortedItems = items.sorted {
            if $0.visibleStart == $1.visibleStart {
                return $0.visibleEnd < $1.visibleEnd
            }

            return $0.visibleStart < $1.visibleStart
        }

        var clusters: [[WeekColumnVisibleItem]] = []
        var currentCluster: [WeekColumnVisibleItem] = []
        var currentClusterEnd: Date?

        for item in sortedItems {
            if let clusterEnd = currentClusterEnd, item.visibleStart < clusterEnd {
                currentCluster.append(item)
                currentClusterEnd = max(clusterEnd, item.visibleEnd)
            } else {
                if !currentCluster.isEmpty {
                    clusters.append(currentCluster)
                }

                currentCluster = [item]
                currentClusterEnd = item.visibleEnd
            }
        }

        if !currentCluster.isEmpty {
            clusters.append(currentCluster)
        }

        return clusters.flatMap(layoutCluster)
    }

    private func layoutCluster(_ cluster: [WeekColumnVisibleItem]) -> [WeekColumnPositionedItem] {
        var columnEndTimes: [Date] = []
        var assignments: [(item: WeekColumnVisibleItem, column: Int)] = []

        for item in cluster {
            if let column = columnEndTimes.firstIndex(where: { $0 <= item.visibleStart }) {
                columnEndTimes[column] = item.visibleEnd
                assignments.append((item, column))
            } else {
                columnEndTimes.append(item.visibleEnd)
                assignments.append((item, columnEndTimes.count - 1))
            }
        }

        let columnCount = max(columnEndTimes.count, 1)
        return assignments.map { assignment in
            WeekColumnPositionedItem(
                item: assignment.item.item,
                visibleStart: assignment.item.visibleStart,
                visibleEnd: assignment.item.visibleEnd,
                y: assignment.item.y,
                height: assignment.item.height,
                column: assignment.column,
                columnCount: columnCount
            )
        }
    }

    private func blockWidth(
        for positionedItem: WeekColumnPositionedItem,
        dayColumnWidth: CGFloat
    ) -> CGFloat {
        let columnCount = max(positionedItem.columnCount, 1)
        let availableWidth = dayColumnWidth - blockHorizontalPadding * 2
        let totalSpacing = blockColumnSpacing * CGFloat(columnCount - 1)
        return max(1, (availableWidth - totalSpacing) / CGFloat(columnCount))
    }

    private func blockXOffset(
        for positionedItem: WeekColumnPositionedItem,
        dayColumnWidth: CGFloat
    ) -> CGFloat {
        let width = blockWidth(
            for: positionedItem,
            dayColumnWidth: dayColumnWidth
        )
        return blockHorizontalPadding + CGFloat(positionedItem.column) * (width + blockColumnSpacing)
    }

    private func weekTimelineVisualHeight(
        for positionedItem: WeekColumnPositionedItem
    ) -> CGFloat {
        switch positionedItem.item.kind {
        case .actual:
            let duration = positionedItem.visibleEnd.timeIntervalSince(positionedItem.visibleStart)
            return duration < 5 * 60 ? 2 : max(positionedItem.height, 1)
        case .scheduled:
            return max(positionedItem.height, 24)
        }
    }

    private func yPosition(for date: Date, in dayInterval: DateInterval) -> CGFloat {
        if date <= dayInterval.start {
            return 0
        }

        if date >= dayInterval.end {
            return totalHeight
        }

        let components = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minutes = CGFloat(components.hour ?? 0) * 60
            + CGFloat(components.minute ?? 0)
            + CGFloat(components.second ?? 0) / 60
        return minutes / 60 * hourHeight
    }
}

private struct WeekTinyMiniFooterView: View {
    let tasks: [PersistedTinyTaskItem]
    var isCollapsed: Bool
    var isShowingAllMemos: Bool
    var onToggleCollapsed: () -> Void
    var onToggleExpanded: () -> Void
    var onAdd: () -> Void
    var onToggle: (PersistedTinyTaskItem) -> Void
    var onEdit: (PersistedTinyTaskItem) -> Void
    var onDelete: (PersistedTinyTaskItem) -> Void

    private let maxVisibleTasks = 3

    private var visibleTasks: [PersistedTinyTaskItem] {
        isShowingAllMemos ? tasks : Array(tasks.prefix(maxVisibleTasks))
    }

    private var hiddenTaskCount: Int {
        isShowingAllMemos ? 0 : max(0, tasks.count - maxVisibleTasks)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            header

            if !isCollapsed {
                ForEach(visibleTasks, id: \.id) { task in
                    WeekTinyMiniTaskRowView(
                        task: task,
                        onToggle: {
                            onToggle(task)
                        },
                        onEdit: {
                            onEdit(task)
                        },
                        onDelete: {
                            onDelete(task)
                        }
                    )
                }

                if hiddenTaskCount > 0 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            onToggleExpanded()
                        }
                    } label: {
                        Text("+\(hiddenTaskCount) more")
                            .font(AppTypography.text(.caption2, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.leading, 16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(.quaternary.opacity(0.7))
        }
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 4)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    onToggleCollapsed()
                }
            } label: {
                Text(titleText)
                    .font(AppTypography.text(.caption2, weight: .semibold))
                    .foregroundStyle(tasks.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 2)

            Button {
                onAdd()
            } label: {
                Image(systemName: "plus")
                    .font(.caption2.weight(.bold))
                    .frame(width: 18, height: 18)
                    .background(
                        Circle()
                            .fill(Color.accentColor.opacity(0.14))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New memo")
        }
        .frame(height: 17, alignment: .center)
    }

    private var titleText: String {
        tasks.isEmpty ? "Memo" : (tasks.count == 1 ? "Memo 1" : "Memos \(tasks.count)")
    }
}

private struct WeekTinyMiniTaskRowView: View {
    let task: PersistedTinyTaskItem
    var onToggle: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void

    private var isCompleted: Bool {
        task.completedAt != nil
    }

    private var urgency: TinyTaskUrgency {
        TinyTaskPresentation.urgency(for: task)
    }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                onToggle()
            } label: {
                Image(systemName: isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(urgency.controlColor)
                    .frame(width: 12, height: 12)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isCompleted ? "Mark memo incomplete" : "Mark memo complete")

            Button {
                onEdit()
            } label: {
                Text(displayTitle)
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
            Button("Delete", role: .destructive) {
                onDelete()
            }
        }
    }

    private var displayTitle: String {
        TinyTaskPresentation.displayTitle(for: task)
    }
}

private struct WeekColumnVisibleItem {
    var item: WeekTimelineItem
    var visibleStart: Date
    var visibleEnd: Date
    var y: CGFloat
    var height: CGFloat
}

private struct WeekColumnPositionedItem: Identifiable {
    var item: WeekTimelineItem
    var visibleStart: Date
    var visibleEnd: Date
    var y: CGFloat
    var height: CGFloat
    var column: Int
    var columnCount: Int

    var id: String {
        item.id
    }
}

private struct WeekTimelineScrollTarget: Hashable {
    var day: Date
    var hour: Int
}

private struct WeekColumnTimelineBlock: View, Equatable {
    var positionedItem: WeekColumnPositionedItem
    var sessionSurfaceStyleRawValue: String
    var backgroundChoiceRawValue: String
    var alternateBackgroundChoiceRawValue: String?
    var sessionForegroundRGBOverride: RGBColor?
    var categoryThemeRawValue: String
    var onTap: () -> Void

    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    static func == (lhs: Self, rhs: Self) -> Bool {
        let left = lhs.positionedItem
        let right = rhs.positionedItem
        let leftItem = left.item
        let rightItem = right.item

        return leftItem.id == rightItem.id
            && leftItem.kind == rightItem.kind
            && leftItem.title == rightItem.title
            && leftItem.category == rightItem.category
            && leftItem.startTime == rightItem.startTime
            && leftItem.endTime == rightItem.endTime
            && leftItem.locationName == rightItem.locationName
            && leftItem.offTask == rightItem.offTask
            && leftItem.linkedKind == rightItem.linkedKind
            && leftItem.linkedTaskId == rightItem.linkedTaskId
            && leftItem.linkedTaskTitleSnapshot == rightItem.linkedTaskTitleSnapshot
            && leftItem.linkedTaskCategoryNameSnapshot == rightItem.linkedTaskCategoryNameSnapshot
            && metadataIdentity(leftItem.linkedDisplayMetadata)
                == metadataIdentity(rightItem.linkedDisplayMetadata)
            && left.visibleStart == right.visibleStart
            && left.visibleEnd == right.visibleEnd
            && left.y == right.y
            && left.height == right.height
            && left.column == right.column
            && left.columnCount == right.columnCount
            && lhs.sessionSurfaceStyleRawValue == rhs.sessionSurfaceStyleRawValue
            && lhs.backgroundChoiceRawValue == rhs.backgroundChoiceRawValue
            && lhs.alternateBackgroundChoiceRawValue == rhs.alternateBackgroundChoiceRawValue
            && lhs.sessionForegroundRGBOverride == rhs.sessionForegroundRGBOverride
            && lhs.categoryThemeRawValue == rhs.categoryThemeRawValue
    }

    private var item: WeekTimelineItem {
        positionedItem.item
    }

    private var categoryColor: Color {
        (item.linkedDisplayMetadata?.isProject == true ? item.linkedDisplayMetadata?.projectPrimaryTintColor : nil)
            ?? CategoryColor.color(
                for: item.category.colorName,
                theme: selectedCategoryTheme,
                background: selectedBackgroundChoice,
                systemColorScheme: systemColorScheme
            )
    }

    private var parentCategoryColor: Color {
        CategoryColor.color(
            for: item.category.parentColorName ?? item.category.colorName,
            theme: selectedCategoryTheme,
            background: selectedBackgroundChoice,
            systemColorScheme: systemColorScheme
        )
    }

    private var categoryRGB: RGBColor? {
        (item.linkedDisplayMetadata?.isProject == true
            ? item.linkedDisplayMetadata?.projectPrimaryTintRGB
            : nil)
            ?? CategoryColor.rgb(
                for: item.category.colorName,
                theme: selectedCategoryTheme,
                background: selectedBackgroundChoice,
                systemColorScheme: systemColorScheme
            )
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(parentCategoryColor.opacity(0.95))
                    .frame(width: 7)

                HStack(spacing: 0) {
                    Group {
                        if showsContent {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CategoryNameFormatting.title(item.title, categoryName: item.category.name))
                                .font(AppTypography.text(.caption, weight: .semibold))
                                .lineLimit(
                                    TimelineBlockPresentationPolicy.titleLineLimit(
                                        forHeight: positionedItem.height
                                    )
                                )
                                .truncationMode(.tail)

                            if TimelineBlockPresentationPolicy.showsTime(forHeight: positionedItem.height) {
                                Text(DateFormatting.sessionTimeRange(from: item.startTime, to: item.endTime, calendar: calendar, locale: locale))
                                    .font(AppTypography.number(.caption2))
                                    .monospacedDigit()
                                    .lineLimit(positionedItem.height >= 76 ? 4 : 2)
                                    .truncationMode(.tail)
                            }

                            if TimelineBlockPresentationPolicy.showsLocation(forHeight: positionedItem.height),
                               let locationName = item.locationName,
                               !locationName.isEmpty {
                                Label(locationName, systemImage: "mappin.and.ellipse")
                                    .font(AppTypography.text(.caption2))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }

                            if positionedItem.height >= 118, let metadata = item.linkedDisplayMetadata {
                                Label(metadata.kindLabel, systemImage: metadata.symbolName)
                                    .font(AppTypography.text(.caption2, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            } else if positionedItem.height >= 118, let linkedKind = item.linkedKind {
                                Label(linkedKind.linkDisplayLabel, systemImage: "link")
                                    .font(AppTypography.text(.caption2, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .padding(5)
                        } else {
                            Color.clear
                        }
                    }

                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(surface.foregroundColor)
            .background(surface)
            .overlay {
                if item.kind == .scheduled {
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

    private var selectedSessionSurfaceStyle: SessionSurfaceStyle {
        SessionSurfaceStyle.resolved(rawValue: sessionSurfaceStyleRawValue)
    }

    private var selectedBackgroundChoice: AppBackgroundChoice {
        AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue)
    }

    private var alternateBackgroundChoice: AppBackgroundChoice? {
        alternateBackgroundChoiceRawValue.flatMap(AppBackgroundChoice.init(rawValue:))
    }

    private var selectedCategoryTheme: CategoryTheme {
        CategoryTheme.resolved(rawValue: categoryThemeRawValue)
    }

    private var surface: SessionBlockSurface {
        SessionBlockSurface(
            categoryColor: categoryColor,
            categoryRGB: categoryRGB,
            state: item.kind == .actual ? .actual : .planned,
            style: selectedSessionSurfaceStyle,
            background: selectedBackgroundChoice,
            alternateBackground: alternateBackgroundChoice,
            foregroundRGBOverride: sessionForegroundRGBOverride,
            stableIdentifier: item.id,
            height: positionedItem.height,
            cornerRadius: 7,
            offTaskBands: item.offTask?.bands(sessionStart: item.startTime, sessionEnd: item.endTime,
                visibleStart: positionedItem.visibleStart, visibleEnd: positionedItem.visibleEnd) ?? []
        )
    }

    private var showsContent: Bool {
        item.kind == .scheduled || positionedItem.height >= 18
    }

    private static func metadataIdentity(
        _ metadata: LinkedTaskDisplayMetadata?
    ) -> String {
        guard let metadata else { return "" }
        let rgb = metadata.projectPrimaryTintRGB.map {
            "\($0.red),\($0.green),\($0.blue)"
        } ?? ""
        return [
            metadata.title,
            metadata.kindLabel,
            metadata.symbolName,
            metadata.isProject ? "1" : "0",
            metadata.projectPrimarySymbolName ?? "",
            rgb,
        ].joined(separator: "|")
    }
}
