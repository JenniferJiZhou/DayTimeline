import Foundation
import SwiftData
import SwiftUI

#if os(iOS)
import DeviceActivity
#endif

#if os(macOS)
import AppKit
#endif

struct TimelineTemporalBackgroundLayer: View {
    var choice: TimelineTemporalBackgroundChoice
    var pastFraction: Double
    var height: CGFloat

    @ViewBuilder
    var body: some View {
        if let pastColor = choice.pastBackground?.tintColor,
           let futureColor = choice.futureBackground?.tintColor {
            let clampedFraction = min(max(pastFraction, 0), 1)
            VStack(spacing: 0) {
                pastColor
                    .frame(height: height * clampedFraction)
                futureColor
                    .frame(height: height * (1 - clampedFraction))
            }
            .frame(maxWidth: .infinity, alignment: .top)
        } else {
            Color.clear
        }
    }
}

struct DayTimelineView: View {
    @Environment(TimelineSessionInteraction.self) private var sessionInteraction
    @Environment(\.colorScheme) private var systemColorScheme
    let store: CalendarStore
    var actualSelection: ActualCalendarSelection?
    @Binding var displayedDate: Date
    @Binding var viewMode: CalendarViewMode
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var selectedDetailItem: SelectedTimelineItem?
    @State private var pendingEditItem: SelectedTimelineItem?
    @State private var selectedRunningTimerID: String?
    @State private var selectedTimerCompletionID: String?
    @State private var selectedDeadline: DeadlineItem?
    @State private var pendingEditDeadline: DeadlineItem?
    @State private var selectedDeadlineEditor: DeadlineItem?
    @State private var isShowingAllIncompleteDeadlines = false
    @State private var isShowingAllHighImportanceMemos = false
    @State private var hasAutoScrolledToInitialPosition = false
    @State private var displayMode: DayTimelineDisplayMode = .timeline
    @State private var dragSelection: TimelineDragSelection?
    @State private var compareDragColumn: Int?
    @State private var isTinyPanelCollapsed = false
    @State private var tinyPanelHeight: CGFloat = 0
    @State private var floatingTopItemsHeight: CGFloat = 0
    @State private var isShowingNewTinyTask = false
    @State private var editingTinyTask: TinyTaskEditTarget?
    @State private var duplicatingTinyTask: TinyTaskEditTarget?
    @State private var pendingHideTinyIDs: Set<UUID> = []
    @State private var pendingHideTokens: [UUID: UUID] = [:]
    @State private var runningTimerPreviewNow = Date()
    @State private var isShowingScreenTimeRail = false
    @AppStorage(CustomAppearancePreferences.temporalBackgroundChoiceKey)
    private var temporalBackgroundChoiceRawValue = TimelineTemporalBackgroundChoice.off.rawValue
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var personalTaskItems: [PersistedPersonalTaskItem]
    @Query(sort: \PersistedActiveTimer.updatedAt, order: .reverse)
    private var persistedTimers: [PersistedActiveTimer]

    private let calendar: Calendar
    private let onCreateEntry: (TimelineAddRequest) -> Void
    private let onSelectItem: (SelectedTimelineItem) -> Void
    private let onShowQuickCalendar: () -> Void
    #if os(macOS)
    private let labelWidth: CGFloat = 0
    private let trailingPadding: CGFloat = TimelineHourLabelLayout.gutterWidth
    #else
    private let labelWidth: CGFloat = 56
    private let trailingPadding: CGFloat = 16
    #endif
    private let contentSpacing: CGFloat = 12
    private let verticalPadding: CGFloat = 16
    private let compareColumnHeaderHeight: CGFloat = 28
    private let compareColumnSpacing: CGFloat = 10
    private let compareMinimumColumnWidth: CGFloat = 160
    private let nonTodayDefaultScrollHour = 8
    private let autoScrollBreathingRoomMinutes = 30
    private let scrollAnchorIntervalMinutes = 15
    private let horizontalSwipeThreshold: CGFloat = 50
    private let runningTimerPreviewTick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let maxVisibleHighImportanceMemos = 3

    init(
        store: CalendarStore,
        displayedDate: Binding<Date>,
        viewMode: Binding<CalendarViewMode>,
        calendar: Calendar = .current,
        onCreateEntry: @escaping (TimelineAddRequest) -> Void = { _ in },
        onSelectItem: @escaping (SelectedTimelineItem) -> Void = { _ in },
        onShowQuickCalendar: @escaping () -> Void = {},
        actualSelection: ActualCalendarSelection? = nil
    ) {
        self.store = store
        self.actualSelection = actualSelection
        _displayedDate = displayedDate
        _viewMode = viewMode
        self.calendar = calendar
        self.onCreateEntry = onCreateEntry
        self.onSelectItem = onSelectItem
        self.onShowQuickCalendar = onShowQuickCalendar
    }

    var body: some View {
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        ScrollViewReader { scrollProxy in
            CalendarChromeOverlay(enabled: actualSelection == nil) {
                VStack(alignment: .leading, spacing: 0) {
                    header(scrollProxy: scrollProxy)
                    if hasTopSummaryContent {
                        topSummaryCard
                    }
                }
                #if os(macOS)
                .calendarHeaderSurface()
                #endif
            } canvas: { topInset in
                timelineScrollArea(scrollProxy: scrollProxy, topOverlayInset: topInset)
                    .overlay(alignment: .topLeading) {
                        if hasFloatingTopItems {
                            VStack(alignment: .leading, spacing: 7) {
                                if !displayedAllDayOccurrences.isEmpty {
                                    floatingAllDayEventsSection
                                }
                                if !displayedIncompleteDeadlines.isEmpty {
                                    floatingDeadlineSummaryCard
                                }
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 7)
                            .reportsHeight(to: $floatingTopItemsHeight)
                            .padding(.top, topInset)
                        }
                    }
            }
            .overlay(alignment: .bottomTrailing) {
                if actualSelection == nil {
                DayTinyFloatingPanelView(
                    tasks: visibleTinyTasks(for: displayedDate),
                    isCollapsed: $isTinyPanelCollapsed,
                    onAdd: {
                        isShowingNewTinyTask = true
                    },
                    onToggle: { task in
                        toggleTinyTask(task)
                    },
                    onEdit: { task in
                        editingTinyTask = TinyTaskEditTarget(task: task)
                    },
                    onDelete: { task in
                        clearPendingHide(for: task.id)
                        store.deleteTinyTask(id: task.id)
                    }
                )
                .reportsHeight(to: $tinyPanelHeight)
                .padding(.trailing, 18)
                .padding(.bottom, tinyPanelBottomSpacing)
                }
            }
            .navigationTitle(usesCompactHeaderLayout ? "" : "Timeline")
            #if os(iOS)
            .navigationBarTitleDisplayMode(usesCompactHeaderLayout ? .inline : .automatic)
            #endif
            .onAppear {
                runningTimerPreviewNow = Date()
                scrollToDefaultPositionOnFirstAppear(proxy: scrollProxy)
            }
            .onReceive(runningTimerPreviewTick) { date in
                // Only a running timer's block grows over time. Skipping the
                // update otherwise avoids re-rendering the whole day every second.
                guard runningTimerPreviewTimer?.focusState == .running else { return }
                runningTimerPreviewNow = date
            }
            .onChange(of: displayedDate) { _, _ in
                isShowingAllIncompleteDeadlines = false
                isShowingAllHighImportanceMemos = false
                dragSelection = nil
                compareDragColumn = nil
            }
            .onChange(of: displayMode) { _, _ in
                dragSelection = nil
                compareDragColumn = nil
            }
            .onDisappear {
                dragSelection = nil
                compareDragColumn = nil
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
            .sheet(isPresented: runningTimerQuickActionsBinding) {
                if let timer = selectedRunningTimer {
                    RunningTimerQuickActionsSheet(
                        timer: timer,
                        onFinish: finishRunningTimerFromQuickActions
                    )
                }
            }
            .sheet(isPresented: timerCompletionBinding) {
                if let timer = selectedTimerCompletion {
                    TimerCompletionView(store: store, timer: timer)
                        .interactiveDismissDisabled()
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
                        initialTargetDate: displayedDate,
                        initialRangeStartDate: displayedDate,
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
    }

    private func visibleTinyTasks(for date: Date) -> [PersistedTinyTaskItem] {
        guard actualSelection == nil else { return [] }
        return TinyTaskPresentation.dailyVisibleTasks(
            from: store.tinyTasks,
            for: date,
            pendingHideIDs: pendingHideTinyIDs,
            calendar: calendar
        )
    }

    private func highImportanceMemos(for date: Date) -> [PersistedTinyTaskItem] {
        guard actualSelection == nil else { return [] }
        return TinyTaskPresentation.highImportanceTasks(
            from: store.tinyTasks,
            for: date,
            calendar: calendar
        )
    }

    private var selectedRunningTimer: PersistedActiveTimer? {
        guard let selectedRunningTimerID else {
            return nil
        }

        return persistedTimers.first { $0.idValue == selectedRunningTimerID }
    }

    private var selectedTimerCompletion: PersistedActiveTimer? {
        guard let selectedTimerCompletionID else {
            return nil
        }

        return persistedTimers.first { $0.idValue == selectedTimerCompletionID }
    }

    private var runningTimerQuickActionsBinding: Binding<Bool> {
        Binding {
            selectedRunningTimer != nil
        } set: { isPresented in
            if !isPresented {
                selectedRunningTimerID = nil
            }
        }
    }

    private var timerCompletionBinding: Binding<Bool> {
        Binding {
            selectedTimerCompletion != nil
        } set: { isPresented in
            if !isPresented {
                selectedTimerCompletionID = nil
            }
        }
    }

    private func finishRunningTimerFromQuickActions(timerID: String) {
        selectedRunningTimerID = nil
        DispatchQueue.main.async {
            selectedTimerCompletionID = timerID
        }
    }

    private func toggleTinyTask(_ task: PersistedTinyTaskItem) {
        if task.completedAt == nil {
            let token = UUID()
            pendingHideTinyIDs.insert(task.id)
            pendingHideTokens[task.id] = token
            store.toggleTinyTaskCompleted(id: task.id)
            schedulePendingHide(for: task.id, token: token)
        } else {
            clearPendingHide(for: task.id)
            store.toggleTinyTaskCompleted(id: task.id)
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

    private func header(scrollProxy: ScrollViewProxy) -> some View {
        HStack(spacing: dayHeaderSpacing) {
            ForEach(
                DayHeaderLayoutPolicy.controls(
                    includesScreenTime: includesScreenTimeHeaderControl
                ),
                id: \.self
            ) { control in
                dayHeaderControl(control, scrollProxy: scrollProxy)
            }
        }
        .padding(.horizontal, dayHeaderHorizontalPadding)
        .calendarHeaderVerticalPadding(dayHeaderVerticalPadding)
    }

    @ViewBuilder
    private func dayHeaderControl(
        _ control: DayHeaderControlRole,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        switch control {
        case .dateTitle:
            dayNavigationDateLabel

        case .calendar:
            Button(action: onShowQuickCalendar) {
                Label("Quick Calendar", systemImage: "calendar")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

        case .flexibleSpace:
            Spacer(minLength: usesCompactHeaderLayout ? 2 : 8)

        case .viewMode:
            Picker("View Mode", selection: $viewMode) {
                ForEach(actualSelection == nil ? CalendarViewMode.allCases : [.day, .week]) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()

        case .compare:
            if actualSelection == nil {
            Button(displayMode == .timeline ? "Compare" : "Back") {
                toggleCompareMode(proxy: scrollProxy)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(dayHeaderButtonFont)
            }

        case .screenTime:
            #if os(iOS)
            if displayMode == .timeline && actualSelection == nil {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isShowingScreenTimeRail.toggle()
                    }
                } label: {
                    Label(
                        isShowingScreenTimeRail ? "Hide Screen Time" : "Show Screen Time",
                        systemImage: isShowingScreenTimeRail ? "chart.bar.fill" : "chart.bar"
                    )
                    .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .foregroundStyle(isShowingScreenTimeRail ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .accessibilityLabel(isShowingScreenTimeRail ? "Hide Screen Time" : "Show Screen Time")
            }
            #endif

        case .now:
            Button("Now") {
                jumpToNow(proxy: scrollProxy)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(dayHeaderButtonFont)
        }
    }

    private var dayNavigationDateLabel: some View {
        Text(DateFormatting.compactDayTitle(displayedDate))
            .font(AppTypography.dateHeader(size: 26, weight: .semibold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .layoutPriority(1)
            .accessibilityLabel(DateFormatting.compactDayTitle(displayedDate))
    }

    private var includesScreenTimeHeaderControl: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    private var usesCompactHeaderLayout: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var dayHeaderSpacing: CGFloat {
        usesCompactHeaderLayout ? 5 : 8
    }

    private var dayHeaderHorizontalPadding: CGFloat {
        usesCompactHeaderLayout ? 10 : 16
    }

    private var dayHeaderVerticalPadding: CGFloat {
        usesCompactHeaderLayout ? 6 : 10
    }

    private var dayHeaderButtonFont: Font {
        usesCompactHeaderLayout ? AppTypography.text(.caption) : AppTypography.text(.body)
    }

    @ViewBuilder
    private func timelineScrollArea(scrollProxy: ScrollViewProxy, topOverlayInset: CGFloat) -> some View {
        switch displayMode {
        case .timeline:
            horizontalDayNavigation(
                ScrollView(.vertical) {
                    GeometryReader { proxy in
                        timelineCanvas(width: proxy.size.width)
                    }
                    .frame(height: TimelineLayout.totalHeight + 2 * verticalPadding)
                }
                .overlayRevealMargins(top: floatingTopRevealInset, bottom: tinyPanelRevealInset, chromeInset: topOverlayInset)
                .scrollIndicators(.visible),
                scrollProxy: scrollProxy
            )

        case .compare:
            GeometryReader { proxy in
                let canvasWidth = compareCanvasWidth(viewportWidth: proxy.size.width)
                let allowsDateSwipe = canvasWidth <= proxy.size.width + 1

                horizontalDayNavigation(
                    ScrollView([.vertical, .horizontal]) {
                        compareTimelineCanvas(width: canvasWidth)
                            .frame(width: canvasWidth, height: compareCanvasHeight)
                    }
                    .overlayRevealMargins(top: floatingTopRevealInset, bottom: tinyPanelRevealInset, chromeInset: topOverlayInset)
                    .scrollIndicators(.visible),
                    scrollProxy: scrollProxy,
                    isEnabled: allowsDateSwipe
                )
            }
        }
    }

    private var tinyPanelBottomSpacing: CGFloat { 10 }

    /// Only the scroll ends move; the panels stay where they float now.
    private var tinyPanelRevealInset: CGFloat {
        guard actualSelection == nil else { return 0 }
        return TimelineOverlayRevealPolicy.inset(
            overlayExtent: tinyPanelHeight > 0 ? tinyPanelHeight + tinyPanelBottomSpacing : 0,
            contentPadding: verticalPadding,
            gap: 8
        )
    }

    private var floatingTopRevealInset: CGFloat {
        guard hasFloatingTopItems else { return 0 }
        return TimelineOverlayRevealPolicy.inset(
            overlayExtent: floatingTopItemsHeight,
            contentPadding: verticalPadding,
            gap: 2
        )
    }

    @ViewBuilder
    private func horizontalDayNavigation<Content: View>(
        _ content: Content,
        scrollProxy: ScrollViewProxy,
        isEnabled: Bool = true
    ) -> some View {
        #if os(macOS)
        content.macHorizontalScrollNavigation(
            isEnabled: isEnabled,
            threshold: horizontalSwipeThreshold
        ) { dayOffset in
            moveDisplayedDate(by: dayOffset, proxy: scrollProxy)
        }
        #else
        content.simultaneousGesture(
            horizontalDaySwipeGesture(
                scrollProxy: scrollProxy,
                isEnabled: isEnabled
            )
        )
        #endif
    }

    private func timelineCanvas(width: CGFloat) -> some View {
        let contentX = labelWidth + contentSpacing
        let railWidth = activeScreenTimeRailWidth
        let railSpacing = railWidth > 0 ? screenTimeRailSpacing : 0
        let contentWidth = max(0, width - contentX - trailingPadding - railWidth - railSpacing)
        let railX = contentX + contentWidth + railSpacing

        return ZStack(alignment: .topLeading) {
            temporalTimelineBackground(
                contentX: contentX,
                contentWidth: contentWidth,
                topInset: verticalPadding
            )
            .allowsHitTesting(false)

            scrollAnchorMarkers()
                .allowsHitTesting(false)
            blankTimelineTapLayer(contentX: contentX, contentWidth: contentWidth)
            hourGrid(contentX: contentX, contentWidth: contentWidth)
                .allowsHitTesting(false)
            #if os(iOS)
            if railWidth > 0 {
                screenTimeRail(width: railWidth)
                    .offset(x: railX, y: verticalPadding)
                    .allowsHitTesting(false)
            }
            #endif
            dragSelectionPreview(contentX: contentX, contentWidth: contentWidth)
                .allowsHitTesting(false)
            timelineBlocks(contentX: contentX, contentWidth: contentWidth)
            nowIndicator(contentX: contentX, contentWidth: contentWidth)
            #if os(macOS)
            MacTimelineHourLabels(day: displayedDate, calendar: calendar, hourHeight: TimelineLayout.hourHeight,
                background: selectedBackgroundChoice, temporalBackground: selectedTemporalBackgroundChoice)
                .frame(width: contentWidth + trailingPadding, height: TimelineLayout.totalHeight)
                .offset(x: contentX, y: verticalPadding)
            #endif
            TimelineSessionDragPreview(interaction: sessionInteraction, day: displayedDate, width: contentWidth, hourHeight: TimelineLayout.hourHeight, calendar: calendar)
                .frame(width: contentWidth, height: TimelineLayout.totalHeight, alignment: .topLeading)
                .offset(x: contentX, y: verticalPadding)
                .allowsHitTesting(false)
        }
        .frame(
            width: width,
            height: TimelineLayout.totalHeight + 2 * verticalPadding,
            alignment: .topLeading
        )
    }

    private var screenTimeRailSpacing: CGFloat { 6 }

    private var activeScreenTimeRailWidth: CGFloat {
        #if os(iOS)
        guard isShowingScreenTimeRail, displayMode == .timeline else { return 0 }
        return usesCompactHeaderLayout ? 88 : 136
        #else
        return 0
        #endif
    }

    #if os(iOS)
    private func screenTimeRail(width: CGFloat) -> some View {
        DeviceActivityReport(
            .dayTimelineScreenTimeRail,
            filter: screenTimeRailFilter
        )
        .frame(width: width, height: TimelineLayout.totalHeight, alignment: .topLeading)
        .background(Color.secondary.opacity(0.035))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.secondary.opacity(0.16))
                .frame(width: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var screenTimeRailFilter: DeviceActivityFilter {
        let start = calendar.startOfDay(for: displayedDate)
        let end = min(
            calendar.date(byAdding: .day, value: 1, to: start) ?? start,
            Date()
        )
        let safeEnd = max(start.addingTimeInterval(1), end)

        return DeviceActivityFilter(
            segment: .hourly(during: DateInterval(start: start, end: safeEnd)),
            devices: .init([.iPhone])
        )
    }
    #endif

    private func compareTimelineCanvas(width: CGFloat) -> some View {
        let contentX = labelWidth + contentSpacing
        let contentWidth = max(0, width - contentX - trailingPadding)
        let columnWidth = max(1, (contentWidth - compareColumnSpacing) / 2)
        let plannedX = contentX + columnWidth + compareColumnSpacing

        return ZStack(alignment: .topLeading) {
            temporalTimelineBackground(
                contentX: contentX,
                contentWidth: contentWidth,
                topInset: compareTimelineTop
            )
            .allowsHitTesting(false)

            compareScrollAnchorMarkers()
                .allowsHitTesting(false)

            compareColumnHeader("Actual", x: contentX, width: columnWidth)
            compareColumnHeader("Planned", x: plannedX, width: columnWidth)

            compareBlankTimelineTapLayer(columnX: contentX, columnWidth: columnWidth, column: 0)
            compareBlankTimelineTapLayer(columnX: plannedX, columnWidth: columnWidth, column: 1)

            compareHourGrid(contentX: contentX, contentWidth: contentWidth)
                .allowsHitTesting(false)

            if let compareDragColumn {
                dragSelectionPreview(contentX: compareDragColumn == 0 ? contentX : plannedX,
                                     contentWidth: columnWidth)
                    .offset(y: compareColumnHeaderHeight)
                    .allowsHitTesting(false)
            }

            Rectangle()
                .fill(Color.clear)
                .frame(width: 1.25, height: TimelineLayout.totalHeight)
                .overlay {
                    timelineVerticalGridLine(height: TimelineLayout.totalHeight)
                }
                .offset(
                    x: contentX + columnWidth + compareColumnSpacing / 2,
                    y: compareTimelineTop
                )
                .allowsHitTesting(false)

            compareTimelineBlocks(
                items: compareActualItems,
                columnX: contentX,
                columnWidth: columnWidth
            )

            compareTimelineBlocks(
                items: comparePlannedItems,
                columnX: plannedX,
                columnWidth: columnWidth
            )

            compareNowIndicator(contentX: contentX, contentWidth: contentWidth)
            #if os(macOS)
            MacTimelineHourLabels(day: displayedDate, calendar: calendar, hourHeight: TimelineLayout.hourHeight,
                background: selectedBackgroundChoice, temporalBackground: selectedTemporalBackgroundChoice)
                .frame(width: contentWidth + trailingPadding, height: TimelineLayout.totalHeight)
                .offset(x: contentX, y: compareTimelineTop)
            #endif
            TimelineSessionDragPreview(interaction: sessionInteraction, day: displayedDate, width: columnWidth, hourHeight: TimelineLayout.hourHeight, calendar: calendar, plannedColumnOffset: columnWidth + compareColumnSpacing)
                .frame(width: contentWidth, height: TimelineLayout.totalHeight, alignment: .topLeading)
                .offset(x: contentX, y: compareTimelineTop)
                .allowsHitTesting(false)
        }
        .frame(width: width, height: compareCanvasHeight, alignment: .topLeading)
    }

    private func temporalTimelineBackground(
        contentX: CGFloat,
        contentWidth: CGFloat,
        topInset: CGFloat
    ) -> some View {
        #if os(macOS)
        let backgroundWidth = contentWidth + trailingPadding
        #else
        let backgroundWidth = contentWidth
        #endif
        return TimelineView(.periodic(from: .now, by: 60)) { context in
            TimelineTemporalBackgroundLayer(
                choice: selectedTemporalBackgroundChoice,
                pastFraction: TimelineTemporalBackgroundPolicy.pastFraction(
                    for: displayedDate,
                    comparedTo: context.date,
                    calendar: calendar
                ),
                height: TimelineLayout.totalHeight
            )
            .frame(width: backgroundWidth, height: TimelineLayout.totalHeight)
        }
        .offset(x: contentX, y: topInset)
    }

    private var selectedTemporalBackgroundChoice: TimelineTemporalBackgroundChoice {
        selectedBackgroundChoice == .system
            ? TimelineTemporalBackgroundChoice.resolved(rawValue: temporalBackgroundChoiceRawValue)
            : .off
    }

    private var selectedBackgroundChoice: AppBackgroundChoice {
        AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue)
    }

    private func timelineForegroundColor(at moment: Date, comparedTo now: Date = .now) -> Color {
        CalendarBackgroundPolicy.foregroundRGB(
            at: moment,
            comparedTo: now,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: selectedTemporalBackgroundChoice
        )?.color ?? .secondary
    }

    private func timelineBackgroundChoices(from start: Date, to end: Date) -> [AppBackgroundChoice] {
        let dayInterval = calendar.dateInterval(of: .day, for: displayedDate)
        let visibleStart = dayInterval.map { max(start, $0.start) } ?? start
        let visibleEnd = dayInterval.map { min(end, $0.end) } ?? end
        return CalendarBackgroundPolicy.sessionTextBackgrounds(
            from: visibleStart,
            to: max(visibleStart, visibleEnd),
            comparedTo: .now,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: selectedTemporalBackgroundChoice
        )
    }

    private func timelineSessionForegroundRGB(
        for backgrounds: [AppBackgroundChoice]
    ) -> RGBColor? {
        guard let textBackground = backgrounds.first else {
            return nil
        }
        return CalendarBackgroundPolicy.foregroundRGB(
            for: textBackground,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: selectedTemporalBackgroundChoice
        )
    }

    private var canvasForegroundColor: Color {
        let temporal = TimelineTemporalBackgroundChoice.resolved(
            rawValue: temporalBackgroundChoiceRawValue
        )
        let background = CalendarBackgroundPolicy.effectiveBackground(
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: temporal,
            systemColorScheme: systemColorScheme
        )
        return CalendarBackgroundPolicy.foregroundRGB(
            for: background,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: temporal
        )?.color ?? .secondary
    }

    @ViewBuilder
    private func timelineVerticalGridLine(height: CGFloat) -> some View {
        if selectedBackgroundChoice == .system,
           let past = selectedTemporalBackgroundChoice.pastBackground,
           let future = selectedTemporalBackgroundChoice.futureBackground {
            let fraction = TimelineTemporalBackgroundPolicy.pastFraction(
                for: displayedDate,
                comparedTo: .now,
                calendar: calendar
            )
            VStack(spacing: 0) {
                (CalendarBackgroundPolicy.foregroundRGB(
                    for: past,
                    selectedBackground: selectedBackgroundChoice,
                    temporalBackground: selectedTemporalBackgroundChoice
                )?.color ?? Color.secondary)
                    .opacity(0.22)
                    .frame(height: height * fraction)
                (CalendarBackgroundPolicy.foregroundRGB(
                    for: future,
                    selectedBackground: selectedBackgroundChoice,
                    temporalBackground: selectedTemporalBackgroundChoice
                )?.color ?? Color.secondary)
                    .opacity(0.22)
                    .frame(height: height * (1 - fraction))
            }
        } else {
            (selectedBackgroundChoice.resolvedForegroundColor ?? Color.secondary)
                .opacity(0.22)
        }
    }

    private func compareCanvasWidth(viewportWidth: CGFloat) -> CGFloat {
        let minimumWidth = labelWidth
            + contentSpacing
            + compareMinimumColumnWidth * 2
            + compareColumnSpacing
            + trailingPadding
        return max(viewportWidth, minimumWidth)
    }

    private var compareTimelineTop: CGFloat {
        verticalPadding + compareColumnHeaderHeight
    }

    private var scrollAnchorMinutes: [Int] {
        Array(stride(from: 0, to: TimelineLayout.minutesPerDay, by: scrollAnchorIntervalMinutes))
    }

    private var scrollAnchorHeight: CGFloat {
        CGFloat(scrollAnchorIntervalMinutes) / 60 * TimelineLayout.hourHeight
    }

    private var compareCanvasHeight: CGFloat {
        TimelineLayout.totalHeight + compareTimelineTop + verticalPadding
    }

    private func compareColumnHeader(
        _ title: String,
        x: CGFloat,
        width: CGFloat
    ) -> some View {
        Text(title)
            .font(AppTypography.text(.caption, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: width, height: compareColumnHeaderHeight, alignment: .leading)
            .padding(.horizontal, 6)
            .offset(x: x, y: verticalPadding / 2)
    }

    private func compareBlankTimelineTapLayer(
        columnX: CGFloat,
        columnWidth: CGFloat,
        column: Int
    ) -> some View {
        #if os(macOS)
        creationSurface(compareColumn: column)
            .frame(width: columnWidth, height: TimelineLayout.totalHeight)
            .timelineSessionDrop(interaction: sessionInteraction, day: displayedDate, hourHeight: TimelineLayout.hourHeight, calendar: calendar)
            .offset(x: columnX, y: compareTimelineTop)
            .accessibilityLabel("Add time block")
        #else
        Rectangle()
            .fill(Color.clear)
            .frame(width: columnWidth, height: TimelineLayout.totalHeight)
            .contentShape(Rectangle())
            .timelineSessionDrop(interaction: sessionInteraction, day: displayedDate, hourHeight: TimelineLayout.hourHeight, calendar: calendar)
            .offset(x: columnX, y: compareTimelineTop)
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        handleBlankTimelineTap(at: value.location.y)
                    }
            )
            .accessibilityLabel("Add time block")
        #endif
    }

    private var hasTopSummaryContent: Bool {
        !displayedHighImportanceMemos.isEmpty
    }

    private var hasFloatingTopItems: Bool {
        !displayedAllDayOccurrences.isEmpty || !displayedIncompleteDeadlines.isEmpty
    }

    private var topSummaryCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !displayedHighImportanceMemos.isEmpty {
                highImportanceMemoSection
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 7)
    }

    private var deadlineSummaryCard: some View {
        deadlineSummarySection
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(.quaternary.opacity(0.7))
        }
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .environment(\.colorScheme, floatingDeadlineBackground.calendarColorScheme ?? systemColorScheme)
        .foregroundStyle(timelineForegroundColor(at: calendar.startOfDay(for: displayedDate)))
    }

    private var floatingDeadlineBackground: AppBackgroundChoice {
        CalendarBackgroundPolicy.background(
            at: calendar.startOfDay(for: displayedDate),
            comparedTo: .now,
            selectedBackground: selectedBackgroundChoice,
            temporalBackground: selectedTemporalBackgroundChoice
        )
    }

    @ViewBuilder
    private var floatingDeadlineSummaryCard: some View {
        #if os(macOS)
        // Like the all-day labels, DDL controls need native mouse hits above
        // the AppKit timeline creation surface, not only a painted overlay.
        deadlineSummaryCard.hidden()
            .overlay {
                DayAllDayFloatingHost(content: deadlineSummaryCard
                    .environment(\.colorScheme, floatingDeadlineBackground.calendarColorScheme ?? systemColorScheme))
            }
        #else
        deadlineSummaryCard
        #endif
    }

    private var highImportanceMemoSection: some View {
        let allMemos = displayedHighImportanceMemos
        let visibleMemos = isShowingAllHighImportanceMemos
            ? allMemos
            : Array(allMemos.prefix(maxVisibleHighImportanceMemos))
        let hiddenCount = isShowingAllHighImportanceMemos
            ? 0
            : max(0, allMemos.count - maxVisibleHighImportanceMemos)

        return VStack(alignment: .leading, spacing: 6) {
            ForEach(visibleMemos, id: \.id) { memo in
                HighImportanceMemoChipView(
                    memo: memo,
                    fillsAvailableWidth: false,
                    onToggle: {
                        toggleTinyTask(memo)
                    },
                    onEdit: {
                        editingTinyTask = TinyTaskEditTarget(task: memo)
                    },
                    onDelete: {
                        clearPendingHide(for: memo.id)
                        store.deleteTinyTask(id: memo.id)
                    }
                )
                .fixedSize(horizontal: true, vertical: true)
            }

            if hiddenCount > 0 {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isShowingAllHighImportanceMemos = true
                    }
                } label: {
                    Text("+\(hiddenCount) more")
                        .font(AppTypography.text(.caption, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.secondary.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: true)
            }
        }
    }

    private var allDayEventsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(displayedAllDayOccurrences) { occurrence in
                AllDayScheduledEventRowView(
                    title: occurrence.event.title,
                    category: occurrence.event.category,
                    onTap: {
                        selectTimelineItem(selectedItem(for: occurrence))
                    }
                )
            }
        }
    }

    @ViewBuilder
    private var floatingAllDayEventsSection: some View {
        #if os(macOS)
        // A SwiftUI gesture painted over an AppKit creation surface otherwise
        // loses native mouse hits to that surface. Keep a real hosting view
        // above the scroll view, sized only to the labels (not the clear gaps).
        allDayEventsSection.hidden()
            .overlay {
                DayAllDayFloatingHost(content: allDayEventsSection
                    .environment(\.colorScheme, systemColorScheme))
            }
        #else
        allDayEventsSection
        #endif
    }

    private var deadlineSummarySection: some View {
        let presentation = WeekDeadlineHeaderLayoutPolicy.presentation(
            completionStates: displayedDeadlines.map(\.isCompleted),
            isCollapsed: !isShowingAllIncompleteDeadlines
        )
        let visibleDeadlines = Array(
            displayedIncompleteDeadlines.prefix(presentation.visibleIncompleteCount)
        )

        return VStack(alignment: .leading, spacing: 3) {
            CompactDeadlineListView(
                deadlines: visibleDeadlines,
                maxVisibleIncomplete: visibleDeadlines.count,
                showsMetadata: false,
                rowHeight: 20,
                emphasizesOverdue: true,
                isShowingIncomplete: true,
                usesCompactDueSpacing: true,
                showsHideFinishedAction: false,
                isShowingAllIncomplete: .constant(true),
                isShowingFinished: .constant(false),
                onToggleCompletion: { deadline in
                    store.toggleDeadlineCompletion(deadline)
                },
                onEdit: { deadline in
                    selectedDeadline = deadline
                }
            )

            if presentation.showsChevron {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isShowingAllIncompleteDeadlines.toggle()
                    }
                } label: {
                    Image(
                        systemName: isShowingAllIncompleteDeadlines
                            ? "chevron.up"
                            : "chevron.down"
                    )
                    .font(AppTypography.number(.caption2, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    isShowingAllIncompleteDeadlines
                        ? "Collapse tasks"
                        : "Expand tasks"
                )
            }
        }
    }

    private func scrollAnchorMarkers() -> some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: verticalPadding)

            ForEach(scrollAnchorMinutes, id: \.self) { minute in
                Color.clear
                    .frame(height: scrollAnchorHeight)
                    .id(TimelineScrollTarget.minute(minute))
            }

            Color.clear
                .frame(height: verticalPadding)
        }
        .frame(width: 1)
    }

    private func compareScrollAnchorMarkers() -> some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: compareTimelineTop)

            ForEach(scrollAnchorMinutes, id: \.self) { minute in
                Color.clear
                    .frame(height: scrollAnchorHeight)
                    .id(TimelineScrollTarget.minute(minute))
            }

            Color.clear
                .frame(height: verticalPadding)
        }
        .frame(width: 1)
    }

    private func blankTimelineTapLayer(
        contentX: CGFloat,
        contentWidth: CGFloat
    ) -> some View {
        #if os(macOS)
        return creationSurface()
            .frame(width: contentWidth, height: TimelineLayout.totalHeight)
            .timelineSessionDrop(interaction: sessionInteraction, day: displayedDate, hourHeight: TimelineLayout.hourHeight, calendar: calendar)
            .offset(x: contentX, y: verticalPadding)
            .accessibilityLabel("Add time block")
        #else
        return Rectangle()
            .fill(Color.clear)
            .frame(width: contentWidth, height: TimelineLayout.totalHeight)
            .contentShape(Rectangle())
            .timelineSessionDrop(interaction: sessionInteraction, day: displayedDate, hourHeight: TimelineLayout.hourHeight, calendar: calendar)
            .offset(x: contentX, y: verticalPadding)
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        handleBlankTimelineTap(at: value.location.y)
                    }
            )
            .accessibilityLabel("Add time block")

        #endif
    }

    private func hourGrid(contentX: CGFloat, contentWidth: CGFloat) -> some View {
        ForEach(0...TimelineLayout.hoursPerDay, id: \.self) { hour in
            let y = verticalPadding + CGFloat(hour) * TimelineLayout.hourHeight
            let moment = calendar.date(
                byAdding: .hour,
                value: hour,
                to: calendar.startOfDay(for: displayedDate)
            ) ?? displayedDate
            let gridForeground = timelineForegroundColor(at: moment)

            #if !os(macOS)
            Text(DateFormatting.hourLabel(hour))
                .font(AppTypography.number(.caption))
                .foregroundStyle(canvasForegroundColor.opacity(0.72))
                .frame(width: labelWidth, alignment: .trailing)
                .offset(y: y - 7)
            #endif

            Rectangle()
                .fill(gridForeground.opacity(hour == 0 || hour == 24 ? 0.3 : 0.16))
                .frame(
                    width: contentWidth,
                    height: hour == 0 || hour == 24 ? 1.25 : 0.75
                )
                .offset(x: contentX, y: y)
        }
    }

    private func compareHourGrid(contentX: CGFloat, contentWidth: CGFloat) -> some View {
        ForEach(0...TimelineLayout.hoursPerDay, id: \.self) { hour in
            let y = compareTimelineTop + CGFloat(hour) * TimelineLayout.hourHeight
            let moment = calendar.date(
                byAdding: .hour,
                value: hour,
                to: calendar.startOfDay(for: displayedDate)
            ) ?? displayedDate
            let gridForeground = timelineForegroundColor(at: moment)

            #if !os(macOS)
            Text(DateFormatting.hourLabel(hour))
                .font(AppTypography.number(.caption))
                .foregroundStyle(canvasForegroundColor.opacity(0.72))
                .frame(width: labelWidth, alignment: .trailing)
                .offset(y: y - 7)
            #endif

            Rectangle()
                .fill(gridForeground.opacity(hour == 0 || hour == 24 ? 0.3 : 0.16))
                .frame(
                    width: contentWidth,
                    height: hour == 0 || hour == 24 ? 1.25 : 0.75
                )
                .offset(x: contentX, y: y)
        }
    }

    private func timelineBlocks(
        contentX: CGFloat,
        contentWidth: CGFloat
    ) -> some View {
        let columnSpacing: CGFloat = 6
        let layoutItems = TimelineOverlapLayout.layoutItems(
            for: timelineDisplayItems,
            on: displayedDate,
            calendar: calendar
        )

        return ForEach(layoutItems) { layoutItem in
            let availableWidth = contentWidth
                - CGFloat(max(layoutItem.columnCount - 1, 0)) * columnSpacing
            let columnWidth = max(0, availableWidth / CGFloat(max(layoutItem.columnCount, 1)))
            let xOffset = CGFloat(layoutItem.column) * (columnWidth + columnSpacing)
            let linkedMetadata = linkedDisplayMetadata(for: layoutItem.displayItem)
            let isRunningTimer = layoutItem.displayItem.kind == .runningTimer
            let usesCompactActualGeometry = isRunningTimer
                || layoutItem.displayItem.kind == .actualSession
            let blockHeight = timelineVisualHeight(for: layoutItem)
            let hitTargetHeight = usesCompactActualGeometry
                ? TimelineSessionHitArea.height(visualHeight: blockHeight, hourHeight: TimelineLayout.hourHeight)
                : blockHeight
            let tapAction = timelineBlockTapAction(for: layoutItem.displayItem)
            let surfaceBackgrounds = timelineBackgroundChoices(
                from: layoutItem.displayItem.startTime,
                to: layoutItem.displayItem.endTime
            )
            let sessionForegroundRGB = timelineSessionForegroundRGB(for: surfaceBackgrounds)

            Group {
                if usesCompactActualGeometry {
                    ZStack(alignment: .top) {
                        Color.clear
                            .frame(width: columnWidth, height: hitTargetHeight)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                tapAction?()
                            }

                        TimelineBlockView(
                            title: layoutItem.displayItem.title,
                            category: layoutItem.displayItem.category,
                            startTime: layoutItem.displayItem.startTime,
                            endTime: layoutItem.displayItem.endTime,
                            locationName: layoutItem.displayItem.locationName,
                            linkedKind: layoutItem.height >= 66 ? layoutItem.displayItem.linkedKind : nil,
                            linkedDisplayMetadata: layoutItem.height >= 66 ? linkedMetadata : nil,
                            primaryColorOverride: linkedMetadata?.isProject == true ? linkedMetadata?.projectPrimaryTintColor : nil,
                            primaryRGBOverride: linkedMetadata?.isProject == true ? linkedMetadata?.projectPrimaryTintRGB : nil,
                            stableIdentifier: layoutItem.displayItem.id,
                            kind: blockKind(for: layoutItem.displayItem.kind),
                            canvasBackgroundOverride: surfaceBackgrounds.first,
                            alternateCanvasBackgroundOverride: surfaceBackgrounds.dropFirst().first,
                            sessionForegroundRGBOverride: sessionForegroundRGB,
                            contentStyle: contentStyle(for: layoutItem),
                            availableHeight: blockHeight,
                            showsStartMarker: isRunningTimer,
                            offTaskBands: layoutItem.displayItem.offTaskBands(on: displayedDate, calendar: calendar),
                            onTap: nil
                        )
                        .frame(width: columnWidth, height: blockHeight)
                        .allowsHitTesting(false)
                    }
                    .frame(width: columnWidth, height: hitTargetHeight, alignment: .top)
                } else {
                    TimelineBlockView(
                        title: layoutItem.displayItem.title,
                        category: layoutItem.displayItem.category,
                        startTime: layoutItem.displayItem.startTime,
                        endTime: layoutItem.displayItem.endTime,
                        locationName: layoutItem.displayItem.locationName,
                        linkedKind: layoutItem.height >= 66 ? layoutItem.displayItem.linkedKind : nil,
                        linkedDisplayMetadata: layoutItem.height >= 66 ? linkedMetadata : nil,
                        primaryColorOverride: linkedMetadata?.isProject == true ? linkedMetadata?.projectPrimaryTintColor : nil,
                        primaryRGBOverride: linkedMetadata?.isProject == true ? linkedMetadata?.projectPrimaryTintRGB : nil,
                        stableIdentifier: layoutItem.displayItem.id,
                        kind: blockKind(for: layoutItem.displayItem.kind),
                        canvasBackgroundOverride: surfaceBackgrounds.first,
                        alternateCanvasBackgroundOverride: surfaceBackgrounds.dropFirst().first,
                        sessionForegroundRGBOverride: sessionForegroundRGB,
                        contentStyle: contentStyle(for: layoutItem),
                        availableHeight: blockHeight,
                        onTap: tapAction
                    )
                    .frame(width: columnWidth, height: blockHeight)
                }
            }
            .timelineSessionDrag(layoutItem.displayItem.sessionReference, interaction: sessionInteraction, day: displayedDate, originY: layoutItem.y, visibleStart: max(layoutItem.displayItem.startTime, calendar.startOfDay(for: displayedDate)), hourHeight: TimelineLayout.hourHeight, calendar: calendar, isEnabled: actualSelection == nil, onTap: tapAction)
            .overlay { ActualSelectionMark(selection: actualSelection, actualID: layoutItem.displayItem.sourceID) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(CategoryNameFormatting.title(layoutItem.displayItem.title, categoryName: layoutItem.displayItem.category.name)), \(DateFormatting.sessionTimeRange(from: layoutItem.displayItem.startTime, to: layoutItem.displayItem.endTime, calendar: calendar))")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { tapAction?() }
            .offset(x: contentX + xOffset, y: verticalPadding + layoutItem.y)
        }
    }

    private func compareTimelineBlocks(
        items: [DayComparisonItem],
        columnX: CGFloat,
        columnWidth: CGFloat
    ) -> some View {
        let columnSpacing: CGFloat = 5
        let itemsByID = Dictionary(
            items.map { ($0.displayItem.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let layoutItems = TimelineOverlapLayout.layoutItems(
            for: items.map(\.displayItem),
            on: displayedDate,
            calendar: calendar
        )

        return ForEach(layoutItems) { layoutItem in
            let availableWidth = columnWidth
                - CGFloat(max(layoutItem.columnCount - 1, 0)) * columnSpacing
            let blockWidth = max(0, availableWidth / CGFloat(max(layoutItem.columnCount, 1)))
            let xOffset = CGFloat(layoutItem.column) * (blockWidth + columnSpacing)
            let comparisonItem = itemsByID[layoutItem.displayItem.id]
            let blockHeight = timelineVisualHeight(for: layoutItem)
            let hitTargetHeight = layoutItem.displayItem.kind == .actualSession
                ? TimelineSessionHitArea.height(visualHeight: blockHeight, hourHeight: TimelineLayout.hourHeight)
                : blockHeight
            let surfaceBackgrounds = timelineBackgroundChoices(
                from: layoutItem.displayItem.startTime,
                to: layoutItem.displayItem.endTime
            )
            let sessionForegroundRGB = timelineSessionForegroundRGB(for: surfaceBackgrounds)

            ZStack(alignment: .top) {
                Color.clear
                    .frame(width: blockWidth, height: hitTargetHeight)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let selection = comparisonItem?.selection {
                            selectTimelineItem(selection)
                        }
                    }

                TimelineBlockView(
                    title: layoutItem.displayItem.title,
                    category: layoutItem.displayItem.category,
                    startTime: layoutItem.displayItem.startTime,
                    endTime: layoutItem.displayItem.endTime,
                    locationName: layoutItem.displayItem.locationName,
                    linkedKind: nil,
                    linkedDisplayMetadata: nil,
                    primaryColorOverride: nil,
                    primaryRGBOverride: nil,
                    stableIdentifier: layoutItem.displayItem.id,
                    kind: blockKind(for: layoutItem.displayItem.kind),
                    canvasBackgroundOverride: surfaceBackgrounds.first,
                    alternateCanvasBackgroundOverride: surfaceBackgrounds.dropFirst().first,
                    sessionForegroundRGBOverride: sessionForegroundRGB,
                    contentStyle: contentStyle(for: layoutItem),
                    availableHeight: blockHeight,
                    offTaskBands: layoutItem.displayItem.offTaskBands(on: displayedDate, calendar: calendar),
                    onTap: nil
                )
                .frame(width: blockWidth, height: blockHeight)
                .allowsHitTesting(false)
                .overlay {
                    if comparisonItem?.plannedTreatment == .loggedSnapshot {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(
                                CategoryColor.color(for: layoutItem.displayItem.category.colorName).opacity(0.85),
                                lineWidth: 1.5
                            )
                    }
                }
            }
            .frame(width: blockWidth, height: hitTargetHeight, alignment: .top)
            .timelineSessionDrag(comparisonSessionReference(for: layoutItem.displayItem, selection: comparisonItem?.selection), interaction: sessionInteraction, day: displayedDate, originY: layoutItem.y, visibleStart: max(layoutItem.displayItem.startTime, calendar.startOfDay(for: displayedDate)), hourHeight: TimelineLayout.hourHeight, calendar: calendar, onTap: { if let selection = comparisonItem?.selection { selectTimelineItem(selection) } })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(CategoryNameFormatting.title(layoutItem.displayItem.title, categoryName: layoutItem.displayItem.category.name)), \(DateFormatting.sessionTimeRange(from: layoutItem.displayItem.startTime, to: layoutItem.displayItem.endTime, calendar: calendar))")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                if let selection = comparisonItem?.selection { selectTimelineItem(selection) }
            }
            .offset(x: columnX + xOffset, y: compareTimelineTop + layoutItem.y)
        }
    }

    private func comparisonSessionReference(for item: TimelineDisplayItem, selection: SelectedTimelineItem?) -> TimelineSessionReference? {
        switch selection {
        case let .scheduledEvent(id, occurrence):
            return .init(kind: .plan, sourceID: id, start: occurrence?.startTime ?? item.startTime, end: occurrence?.endTime ?? item.endTime, title: item.title)
        case let .actualSession(id):
            guard item.kind == .actualSession else { return nil }
            return .init(kind: .actual, sourceID: id, start: item.startTime, end: item.endTime, title: item.title)
        case nil:
            return item.sessionReference
        }
    }

    @ViewBuilder
    private func nowIndicator(contentX: CGFloat, contentWidth: CGFloat) -> some View {
        if isDisplayedDateToday {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let y = verticalPadding + TimelineLayout.yPosition(
                    for: context.date,
                    on: displayedDate,
                    calendar: calendar
                )

                ContinuousNowIndicator(time: DateFormatting.clockTime24Hour(context.date, calendar: calendar))
                    .frame(width: contentWidth + 4)
                    .offset(x: contentX - 4, y: y - ContinuousNowIndicator.baseline)
                .accessibilityLabel(
                    "Current time \(DateFormatting.clockTime24Hour(context.date, calendar: calendar))"
                )
            }
        }
    }

    @ViewBuilder
    private func dragSelectionPreview(
        contentX: CGFloat,
        contentWidth: CGFloat
    ) -> some View {
        if let dragSelection,
           calendar.isDate(dragSelection.day, inSameDayAs: displayedDate) {
            TimelineDragSelectionPreview(
                selection: dragSelection,
                width: contentWidth,
                hourHeight: TimelineLayout.hourHeight,
                calendar: calendar
            )
            .offset(x: contentX, y: verticalPadding)
        }
    }

    @ViewBuilder
    private func compareNowIndicator(contentX: CGFloat, contentWidth: CGFloat) -> some View {
        if isDisplayedDateToday {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let y = compareTimelineTop + TimelineLayout.yPosition(
                    for: context.date,
                    on: displayedDate,
                    calendar: calendar
                )

                ContinuousNowIndicator(time: DateFormatting.clockTime24Hour(context.date, calendar: calendar))
                    .frame(width: contentWidth + 4)
                    .offset(x: contentX - 4, y: y - ContinuousNowIndicator.baseline)
                .accessibilityLabel(
                    "Current time \(DateFormatting.clockTime24Hour(context.date, calendar: calendar))"
                )
            }
        }
    }

    private func handleBlankTimelineTap(at yPosition: CGFloat) {
        let startTime = TimelineLayout.entryStartTime(
            forTimelineYPosition: yPosition,
            on: displayedDate,
            calendar: calendar
        )

        presentAddSheet(startTime: startTime)
    }

    #if os(macOS)
    private func creationSurface(compareColumn: Int? = nil) -> some View {
        MacTimelineCreationSurface(
            onTap: handleBlankTimelineTap,
            onChange: { startY, currentY in
                let selection = TimelineDragSelection(
                    day: displayedDate, startY: startY, currentY: currentY,
                    hourHeight: TimelineLayout.hourHeight, calendar: calendar)
                if dragSelection != selection { dragSelection = selection }
                if compareDragColumn != compareColumn { compareDragColumn = compareColumn }
            },
            onEnd: { startY, currentY in
                let selection = TimelineDragSelection(
                    day: displayedDate, startY: startY, currentY: currentY,
                    hourHeight: TimelineLayout.hourHeight,
                    calendar: calendar
                )
                dragSelection = nil
                compareDragColumn = nil

                guard let selection else {
                    return
                }

                presentAddSheet(
                    startTime: selection.startTime(calendar: calendar),
                    endTime: selection.endTime(calendar: calendar)
                )
            },
            onCancel: { dragSelection = nil; compareDragColumn = nil }
        )
        .id(displayedDate)
    }
    #endif

    private func horizontalDaySwipeGesture(
        scrollProxy: ScrollViewProxy,
        isEnabled: Bool = true
    ) -> some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                handleHorizontalDaySwipe(
                    value,
                    scrollProxy: scrollProxy,
                    isEnabled: isEnabled
                )
            }
    }

    private func handleHorizontalDaySwipe(
        _ value: DragGesture.Value,
        scrollProxy: ScrollViewProxy,
        isEnabled: Bool
    ) {
        guard isEnabled, !sessionInteraction.isActivelyDragging else {
            return
        }

        let horizontalDistance = value.translation.width
        let verticalDistance = value.translation.height

        guard abs(horizontalDistance) >= horizontalSwipeThreshold,
              abs(horizontalDistance) > abs(verticalDistance) else {
            return
        }

        moveDisplayedDate(
            by: horizontalDistance < 0 ? -1 : 1,
            proxy: scrollProxy
        )
    }

    private func scrollToDefaultPositionOnFirstAppear(proxy: ScrollViewProxy) {
        guard !hasAutoScrolledToInitialPosition else {
            return
        }

        hasAutoScrolledToInitialPosition = true

        DispatchQueue.main.async {
            scrollToDefaultPosition(for: displayedDate, proxy: proxy, animated: true)
        }
    }

    private func scrollToDefaultPosition(
        for date: Date,
        proxy: ScrollViewProxy,
        animated: Bool
    ) {
        let targetMinute = defaultTimelineTargetMinute(for: date)
        scrollToTimelineTargetMinute(targetMinute, proxy: proxy, animated: animated)
    }

    private func scrollToCurrentTime(proxy: ScrollViewProxy, animated: Bool) {
        scrollToTimelineTargetMinute(currentTimelineMinute(), proxy: proxy, animated: animated)
    }

    private func currentTimelineMinute(now: Date = .now) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: now)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    private func defaultTimelineTargetMinute(for date: Date) -> Int {
        if calendar.isDate(date, inSameDayAs: .now) {
            return currentTimelineMinute()
        }

        return firstTimedBlockStartMinute(on: date) ?? nonTodayDefaultScrollHour * 60
    }

    private func firstTimedBlockStartMinute(on date: Date) -> Int? {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return nil
        }

        let actualStartMinutes = store.actualSessions(on: date, calendar: calendar).compactMap { session in
            visibleStartMinute(
                startTime: session.startTime,
                endTime: session.endTime,
                in: dayInterval
            )
        }

        let scheduledStartMinutes = store.timedScheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar).compactMap { occurrence in
            visibleStartMinute(
                startTime: occurrence.occurrenceStartTime,
                endTime: occurrence.occurrenceEndTime,
                in: dayInterval
            )
        }

        return (actualStartMinutes + scheduledStartMinutes).min()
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

    private func scrollToTimelineTargetMinute(
        _ targetMinute: Int,
        proxy: ScrollViewProxy,
        animated: Bool
    ) {
        let latestAnchorMinute = TimelineLayout.minutesPerDay - scrollAnchorIntervalMinutes
        let clampedMinute = min(max(visualScrollAnchorMinute(for: targetMinute), 0), latestAnchorMinute)
        let target = TimelineScrollTarget.minute(clampedMinute)

        if animated {
            withAnimation(.easeInOut(duration: 0.35)) {
                proxy.scrollTo(target, anchor: .top)
            }
        } else {
            proxy.scrollTo(target, anchor: .top)
        }
    }

    private func visualScrollAnchorMinute(for targetMinute: Int) -> Int {
        let adjustedMinute = max(targetMinute - autoScrollBreathingRoomMinutes, 0)
        return (adjustedMinute / scrollAnchorIntervalMinutes) * scrollAnchorIntervalMinutes
    }

    private func toggleCompareMode(proxy: ScrollViewProxy) {
        switch displayMode {
        case .timeline:
            displayMode = .compare

            guard isDisplayedDateToday else {
                return
            }

            DispatchQueue.main.async {
                scrollToCurrentTime(proxy: proxy, animated: true)
            }
        case .compare:
            displayMode = .timeline
        }
    }

    private func moveDisplayedDate(by dayOffset: Int, proxy: ScrollViewProxy) {
        let newDate = calendar.date(
            byAdding: .day,
            value: dayOffset,
            to: displayedDate
        ) ?? displayedDate

        setDisplayedDate(newDate, proxy: proxy, scrollToNowIfToday: false)
    }

    private func jumpToNow(proxy: ScrollViewProxy) {
        setDisplayedDate(.now, proxy: proxy, scrollToNowIfToday: true)
    }

    private func setDisplayedDate(
        _ newDate: Date,
        proxy: ScrollViewProxy,
        scrollToNowIfToday: Bool
    ) {
        let normalizedDate = calendar.startOfDay(for: newDate)
        displayedDate = normalizedDate
        hasAutoScrolledToInitialPosition = true

        guard scrollToNowIfToday,
              calendar.isDate(normalizedDate, inSameDayAs: .now)
        else {
            return
        }

        DispatchQueue.main.async {
            scrollToCurrentTime(proxy: proxy, animated: true)
        }
    }

    private func presentAddSheet(startTime: Date, endTime: Date? = nil) {
        guard actualSelection == nil else { return }
        let clampedStartTime = TimelineLayout.clampedEntryStartTime(
            startTime,
            on: displayedDate,
            calendar: calendar
        )
        let resolvedEndTime = endTime.map {
            TimelineLayout.clampedToDisplayedDay($0, on: displayedDate, calendar: calendar)
        } ?? TimelineLayout.defaultEndTime(
            for: clampedStartTime,
            on: displayedDate,
            calendar: calendar
        )

        guard resolvedEndTime > clampedStartTime else {
            return
        }

        onCreateEntry(
            TimelineAddRequest(
                kind: .forStartTime(clampedStartTime),
                startTime: clampedStartTime,
                endTime: resolvedEndTime
            )
        )
    }

    private func selectTimelineItem(_ item: SelectedTimelineItem) {
        if let actualSelection, case let .actualSession(id) = item {
            actualSelection.toggle(id)
            return
        }
        selectedDetailItem = item
    }

    private var timelineDisplayItems: [TimelineDisplayItem] {
        let actualItems = store.actualSessions(on: displayedDate, calendar: calendar).map { session in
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

        if actualSelection != nil { return actualItems }
        let scheduledItems = store.timedScheduledEventOccurrencesForNormalTimeline(on: displayedDate, calendar: calendar).map { occurrence in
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

        if let runningTimerPreviewItem {
            return actualItems + scheduledItems + [runningTimerPreviewItem]
        }

        return actualItems + scheduledItems
    }

    private var runningTimerPreviewItem: TimelineDisplayItem? {
        guard let timer = runningTimerPreviewTimer,
              let startedAt = timer.startedAt,
              let dayInterval = calendar.dateInterval(of: .day, for: displayedDate)
        else {
            return nil
        }

        let elapsedSeconds = max(0, timer.elapsedSeconds(at: runningTimerPreviewNow))
        let displayEndTime = startedAt.addingTimeInterval(elapsedSeconds)

        guard displayEndTime > startedAt,
              startedAt < dayInterval.end,
              displayEndTime > dayInterval.start
        else {
            return nil
        }

        return TimelineDisplayItem(
            id: "running-timer-\(timer.idValue)",
            sourceID: UUID(uuidString: timer.idValue) ?? UUID(),
            kind: .runningTimer,
            title: runningTimerTitle(for: timer),
            category: category(for: timer),
            startTime: startedAt,
            endTime: displayEndTime,
            locationName: nil,
            linkedKind: LinkedTimeBlockItemKind(rawValue: timer.linkedTaskKindRaw ?? ""),
            linkedTaskId: timer.linkedTaskId,
            linkedTaskTitleSnapshot: timer.linkedTaskTitleSnapshot,
            linkedTaskCategoryNameSnapshot: timer.linkedTaskCategoryNameSnapshot
        )
    }

    private var runningTimerPreviewTimer: PersistedActiveTimer? {
        guard let timer = PersistedActiveTimer.activeTimer(in: persistedTimers) else {
            return nil
        }

        switch timer.focusState {
        case .running, .paused:
            return timer
        case .idle, .completed:
            return nil
        }
    }

    private var compareActualItems: [DayComparisonItem] {
        store.actualSessions(on: displayedDate, calendar: calendar).map { session in
            DayComparisonItem(
                displayItem: TimelineDisplayItem(
                    id: "compare-actual-\(session.id.uuidString)",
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
                ),
                selection: .actualSession(session.id)
            )
        }
    }

    private var comparePlannedItems: [DayComparisonItem] {
        (plannedSnapshotComparisonItems + unloggedScheduledComparisonItems)
            .sorted {
                if $0.displayItem.startTime == $1.displayItem.startTime {
                    return $0.displayItem.endTime < $1.displayItem.endTime
                }

                return $0.displayItem.startTime < $1.displayItem.startTime
            }
    }

    private var plannedSnapshotComparisonItems: [DayComparisonItem] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: displayedDate) else {
            return []
        }

        return PlannedOccurrenceComparisonPolicy.uniqueSnapshots(store.actualSessionsWithPlannedOccurrence(overlapping: dayInterval)).compactMap { session in
            guard let plannedStartTime = session.plannedOccurrenceStartTime,
                  let plannedEndTime = session.plannedOccurrenceEndTime,
                  plannedStartTime < dayInterval.end,
                  plannedEndTime > dayInterval.start,
                  plannedStartTime < plannedEndTime
            else {
                return nil
            }

            let category = plannedSnapshotCategory(
                named: session.plannedCategoryNameSnapshot,
                fallback: session.category
            )
            let originalPlan = session.linkedScheduledEventId.flatMap { store.scheduledEvent(id: $0) }
            let title = nonEmptyString(session.plannedTitleSnapshot) ?? "Planned"
            let selection: SelectedTimelineItem
            if let originalPlan {
                selection = .scheduledEvent(originalPlan.id, occurrence: ScheduledOccurrenceContext(startTime: plannedStartTime, endTime: plannedEndTime))
            } else {
                selection = .actualSession(session.id)
            }

            return DayComparisonItem(
                displayItem: TimelineDisplayItem(
                    id: "compare-planned-snapshot-\(session.linkedScheduledEventId ?? session.id)-\(Int64(plannedStartTime.timeIntervalSinceReferenceDate.rounded()))",
                    sourceID: session.linkedScheduledEventId ?? session.id,
                    kind: .scheduledEvent,
                    title: title,
                    category: category,
                    startTime: plannedStartTime,
                    endTime: plannedEndTime,
                    locationName: nonEmptyString(session.plannedLocationSnapshot)
                ),
                selection: selection,
                plannedTreatment: .loggedSnapshot
            )
        }
    }

    private var unloggedScheduledComparisonItems: [DayComparisonItem] {
        store.timedScheduledEventOccurrences(on: displayedDate, calendar: calendar)
            .filter { occurrence in
                !store.isScheduledOccurrenceLogged(
                    eventId: occurrence.event.id,
                    occurrenceStartTime: occurrence.occurrenceStartTime
                )
            }
            .map { occurrence in
                let event = occurrence.event
                return DayComparisonItem(
                    displayItem: TimelineDisplayItem(
                        id: "compare-planned-\(occurrence.id)",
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
                    ),
                    selection: selectedItem(for: occurrence),
                    plannedTreatment: .unloggedScheduledOccurrence
                )
            }
    }

    private func plannedSnapshotCategory(
        named categoryName: String?,
        fallback: LifeCategory
    ) -> LifeCategory {
        guard let categoryName = nonEmptyString(categoryName) else {
            return fallback
        }

        if let category = store.categories.first(where: { $0.name == categoryName }) {
            return category
        }

        return LifeCategory(
            id: fallback.id,
            name: categoryName,
            symbolName: fallback.symbolName,
            colorName: fallback.colorName,
            sortOrder: fallback.sortOrder
        )
    }

    private func linkedDisplayMetadata(for item: TimelineDisplayItem) -> LinkedTaskDisplayMetadata? {
        LinkedTaskDisplayResolver.metadata(
            kind: item.linkedKind,
            id: item.linkedTaskId,
            titleSnapshot: item.linkedTaskTitleSnapshot,
            categoryNameSnapshot: item.linkedTaskCategoryNameSnapshot,
            personalTaskItems: personalTaskItems,
            lifeCategories: store.categories,
            fallbackCategory: item.category
        )
    }

    private func runningTimerTitle(for timer: PersistedActiveTimer) -> String {
        if let title = nonEmptyString(timer.title) {
            return CategoryNameFormatting.title(title, categoryName: timer.categoryName)
        }

        if let linkedTitle = linkedDisplayMetadata(for: timer).flatMap({ metadata in
            metadata.title == metadata.kindLabel ? nil : nonEmptyString(metadata.title)
        }) {
            return linkedTitle
        }

        if let categoryName = nonEmptyString(category(for: timer).name) {
            return CategoryNameFormatting.displayName(categoryName)
        }

        return timer.mode == .focus ? "Focus Timer" : "Regular Timer"
    }

    private func linkedDisplayMetadata(for timer: PersistedActiveTimer) -> LinkedTaskDisplayMetadata? {
        LinkedTaskDisplayResolver.metadata(
            kind: LinkedTimeBlockItemKind(rawValue: timer.linkedTaskKindRaw ?? ""),
            id: timer.linkedTaskId,
            titleSnapshot: timer.linkedTaskTitleSnapshot,
            categoryNameSnapshot: timer.linkedTaskCategoryNameSnapshot,
            personalTaskItems: personalTaskItems,
            lifeCategories: store.categories,
            fallbackCategory: category(for: timer)
        )
    }

    private func category(for timer: PersistedActiveTimer) -> LifeCategory {
        if let category = categorySnapshot(for: timer) {
            return category
        }

        if let fallback = store.categories.first(where: { $0.name == "Other" })
            ?? store.categories.sorted(by: { $0.sortOrder < $1.sortOrder }).first {
            return fallback
        }

        return LifeCategory(
            id: UUID(),
            name: "Timer",
            symbolName: "timer",
            colorName: "blue",
            sortOrder: 0
        )
    }

    private func categorySnapshot(for timer: PersistedActiveTimer) -> LifeCategory? {
        guard let categoryName = nonEmptyString(timer.categoryName),
              let symbolName = nonEmptyString(timer.categorySymbolName),
              let colorName = nonEmptyString(timer.categoryColorName)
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

    private func nonEmptyString(_ value: String?) -> String? {
        guard let value,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }

        return value
    }

    private var displayedAllDayOccurrences: [ScheduledEventOccurrence] {
        guard actualSelection == nil else { return [] }
        if displayMode == .compare {
            return store.scheduledEventOccurrences(on: displayedDate, calendar: calendar).filter(\.event.isAllDay)
        }
        return store.allDayScheduledEventOccurrencesForNormalTimeline(on: displayedDate, calendar: calendar)
    }

    private var displayedDeadlines: [DeadlineItem] {
        actualSelection == nil ? store.deadlines(overlapping: displayedDate, calendar: calendar) : []
    }

    private var displayedIncompleteDeadlines: [DeadlineItem] {
        displayedDeadlines.filter { !$0.isCompleted }
    }

    private var displayedHighImportanceMemos: [PersistedTinyTaskItem] {
        highImportanceMemos(for: displayedDate)
    }

    private var isDisplayedDateToday: Bool {
        calendar.isDate(displayedDate, inSameDayAs: .now)
    }

    private func blockKind(for displayKind: TimelineDisplayItem.Kind) -> TimelineBlockKind {
        switch displayKind {
        case .actualSession:
            .actual
        case .scheduledEvent:
            .scheduled
        case .runningTimer:
            .actual
        }
    }

    private func contentStyle(for layoutItem: TimelineLayoutItem) -> TimelineBlockContentStyle {
        guard layoutItem.displayItem.kind == .runningTimer
                || layoutItem.displayItem.kind == .actualSession
        else {
            return .full
        }

        if layoutItem.height < 18 {
            return .minimal
        }

        if layoutItem.height < 40 {
            return .compact
        }

        return .full
    }

    private func timelineVisualHeight(for layoutItem: TimelineLayoutItem) -> CGFloat {
        switch layoutItem.displayItem.kind {
        case .actualSession:
            return isUnderFiveMinutes(layoutItem.displayItem) ? 2 : max(layoutItem.height, 1)
        case .runningTimer:
            return max(layoutItem.height, 1)
        case .scheduledEvent:
            return max(layoutItem.height, 28)
        }
    }

    private func isUnderFiveMinutes(_ item: TimelineDisplayItem) -> Bool {
        item.endTime.timeIntervalSince(item.startTime) < 5 * 60
    }

    private func timelineBlockTapAction(for displayItem: TimelineDisplayItem) -> (() -> Void)? {
        if displayItem.kind == .runningTimer {
            return {
                selectedRunningTimerID = displayItem.id.replacingOccurrences(
                    of: "running-timer-",
                    with: ""
                )
            }
        }

        guard let selectedItem = selectedItem(for: displayItem) else {
            return nil
        }

        return {
            selectTimelineItem(selectedItem)
        }
    }

    private func selectedItem(for displayItem: TimelineDisplayItem) -> SelectedTimelineItem? {
        switch displayItem.kind {
        case .actualSession:
            return .actualSession(displayItem.sourceID)
        case .scheduledEvent:
            return .scheduledEvent(
                displayItem.sourceID,
                occurrence: ScheduledOccurrenceContext(
                    startTime: displayItem.startTime,
                    endTime: displayItem.endTime
                )
            )
        case .runningTimer:
            return nil
        }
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

    private func openPendingDeadlineEditor() {
        guard let deadline = pendingEditDeadline else {
            return
        }

        pendingEditDeadline = nil
        DispatchQueue.main.async {
            selectedDeadlineEditor = deadline
        }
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

private enum TimelineScrollTarget: Hashable {
    case minute(Int)
}

private enum DayTimelineDisplayMode: String, CaseIterable, Identifiable {
    case timeline = "Timeline"
    case compare = "Compare"

    var id: Self { self }
}

private struct DayComparisonItem: Identifiable {
    var displayItem: TimelineDisplayItem
    var selection: SelectedTimelineItem?
    var plannedTreatment: DayComparePlannedTreatment?

    var id: String {
        displayItem.id
    }
}

private enum DayComparePlannedTreatment {
    case loggedSnapshot
    case unloggedScheduledOccurrence
}

private struct RunningTimerQuickActionsSheet: View {
    @Bindable var timer: PersistedActiveTimer
    var onFinish: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(AppTypography.text(.headline, weight: .semibold))
                        .lineLimit(2)

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        HStack(spacing: 6) {
                            Text("\(formattedClock(timer.elapsedSeconds(at: context.date))) elapsed")
                                .font(AppTypography.number(.title2, weight: .bold))
                                .monospacedDigit()

                            Text("·")
                                .foregroundStyle(.secondary)

                            Text(timer.focusState == .paused ? "Paused" : "Running")
                                .font(AppTypography.text(.subheadline, weight: .medium))
                                .foregroundStyle(timer.focusState == .paused ? .secondary : Color.accentColor)
                        }
                    }
                }

                HStack(spacing: 12) {
                    Button(timer.focusState == .paused ? "Resume" : "Pause") {
                        if timer.mode == .focus {
                            let action: SharedFocusSessionAction = timer.focusState == .paused ? .resume : .pause
                            SharedFocusCoordinator.transition(timer, action: action, in: modelContext)
                        } else {
                            timer.togglePause(at: Date())
                            saveModelChanges()
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(timer.focusState == .completed)

                    Button("Finish") {
                        let timerID = timer.idValue
                        if timer.mode == .focus {
                            SharedFocusCoordinator.transition(timer, action: .finish, in: modelContext)
                        } else {
                            timer.complete(at: Date())
                            saveModelChanges()
                        }
                        dismiss()
                        onFinish(timerID)
                    }
                    .calendarProminentButtonStyle()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(minWidth: 240, idealWidth: 280, maxWidth: 420, minHeight: 120, idealHeight: 140)
            .navigationTitle("Timer")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(width: 320)
        #else
        .frame(maxWidth: 360)
        #endif
    }

    private var title: String {
        let trimmedTitle = timer.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty ? "Running Timer" : trimmedTitle
    }

    private func formattedClock(_ seconds: TimeInterval) -> String {
        let wholeSeconds = max(0, Int(seconds.rounded(.down)))
        let hours = wholeSeconds / 3600
        let minutes = (wholeSeconds % 3600) / 60
        let seconds = wholeSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save running timer changes: \(error)")
        }
    }
}

struct TimelineDragSelection: Equatable {
    var day: Date
    var startMinute: Int
    var endMinute: Int

    init?(
        day: Date,
        startY: CGFloat,
        currentY: CGFloat,
        hourHeight: CGFloat,
        calendar: Calendar
    ) {
        let rawMinuteDistance = abs(currentY - startY) / hourHeight * 60
        guard rawMinuteDistance >= 8 else {
            return nil
        }

        var firstMinute = Self.snappedMinute(for: startY, hourHeight: hourHeight)
        var secondMinute = Self.snappedMinute(for: currentY, hourHeight: hourHeight)

        if firstMinute == secondMinute {
            if currentY >= startY {
                secondMinute = min(Self.minutesPerDay, firstMinute + Self.snapInterval)
            } else {
                firstMinute = max(0, firstMinute - Self.snapInterval)
            }
        }

        let normalizedStartMinute = min(firstMinute, secondMinute)
        let normalizedEndMinute = max(firstMinute, secondMinute)

        guard normalizedEndMinute - normalizedStartMinute >= Self.snapInterval else {
            return nil
        }

        self.day = calendar.startOfDay(for: day)
        self.startMinute = normalizedStartMinute
        self.endMinute = normalizedEndMinute
    }

    func startTime(calendar: Calendar) -> Date {
        calendar.date(
            byAdding: .minute,
            value: startMinute,
            to: calendar.startOfDay(for: day)
        ) ?? calendar.startOfDay(for: day)
    }

    func endTime(calendar: Calendar) -> Date {
        calendar.date(
            byAdding: .minute,
            value: endMinute,
            to: calendar.startOfDay(for: day)
        ) ?? calendar.startOfDay(for: day)
    }

    func yPosition(hourHeight: CGFloat) -> CGFloat {
        CGFloat(startMinute) / 60 * hourHeight
    }

    func height(hourHeight: CGFloat) -> CGFloat {
        CGFloat(endMinute - startMinute) / 60 * hourHeight
    }

    private static let snapInterval = 15
    private static let minutesPerDay = 24 * 60

    private static func snappedMinute(for yPosition: CGFloat, hourHeight: CGFloat) -> Int {
        let clampedY = min(max(yPosition, 0), CGFloat(minutesPerDay) / 60 * hourHeight)
        let rawMinutes = clampedY / hourHeight * 60
        let snappedMinutes = Int((rawMinutes / CGFloat(snapInterval)).rounded()) * snapInterval
        return min(max(snappedMinutes, 0), minutesPerDay)
    }
}

struct TimelineDragSelectionPreview: View {
    var selection: TimelineDragSelection
    var width: CGFloat
    var hourHeight: CGFloat
    var calendar: Calendar

    var body: some View {
        let height = max(selection.height(hourHeight: hourHeight), 18)

        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(.blue.opacity(0.16))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(.blue.opacity(0.55), lineWidth: 1)
            }
            .overlay(alignment: .topLeading) {
                if height >= 24 {
                    Text(
                        DateFormatting.timeRange(
                            from: selection.startTime(calendar: calendar),
                            to: selection.endTime(calendar: calendar)
                        )
                    )
                    .font(AppTypography.text(.caption2, weight: .semibold))
                    .foregroundStyle(.blue)
                    .monospacedDigit()
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
            }
            .frame(width: max(width, 1), height: height)
            .offset(y: selection.yPosition(hourHeight: hourHeight))
    }
}

private struct DayTinyFloatingPanelView: View {
    let tasks: [PersistedTinyTaskItem]
    @Binding var isCollapsed: Bool
    var onAdd: () -> Void
    var onToggle: (PersistedTinyTaskItem) -> Void
    var onEdit: (PersistedTinyTaskItem) -> Void
    var onDelete: (PersistedTinyTaskItem) -> Void

    private let maxVisibleTasks = 3
    @State private var isShowingAllMemos = false

    private var visibleTasks: [PersistedTinyTaskItem] {
        isShowingAllMemos ? tasks : Array(tasks.prefix(maxVisibleTasks))
    }

    private var hiddenTaskCount: Int {
        isShowingAllMemos ? 0 : max(0, tasks.count - maxVisibleTasks)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCollapsed ? 0 : 7) {
            header

            if !isCollapsed {
                if tasks.isEmpty {
                    Text("No memos")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(visibleTasks, id: \.id) { task in
                            DayTinyTaskRowView(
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
                                    isShowingAllMemos = true
                                }
                            } label: {
                                Text("+\(hiddenTaskCount) more")
                                    .font(AppTypography.text(.caption2, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 18)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .onChange(of: tasks.map(\.id)) { _, _ in
            if tasks.count <= maxVisibleTasks {
                isShowingAllMemos = false
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: 238, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(.quaternary.opacity(0.7))
        }
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }

    private var header: some View {
        HStack(spacing: 7) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    isCollapsed.toggle()
                }
            } label: {
                Text(titleText)
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                onAdd()
            } label: {
                Image(systemName: "plus")
                    .font(.caption2.weight(.bold))
                    .frame(width: 22, height: 22)
                    .background(
                        Circle()
                            .fill(Color.accentColor.opacity(0.14))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New memo")
        }
    }

    private var titleText: String {
        tasks.isEmpty ? "Memo" : (tasks.count == 1 ? "Memo 1" : "Memos \(tasks.count)")
    }
}

private struct DayTinyTaskRowView: View {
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
        HStack(spacing: 5) {
            Button {
                onToggle()
            } label: {
                Image(systemName: isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(urgency.controlColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isCompleted ? "Mark memo incomplete" : "Mark memo complete")

            Button {
                onEdit()
            } label: {
                Text(displayTitle)
                    .font(AppTypography.text(.caption))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .strikethrough(isCompleted, color: .secondary)
                    .foregroundStyle(urgency.textColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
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

private extension View {
    func reportsHeight(to height: Binding<CGFloat>) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { height.wrappedValue = proxy.size.height }
                    .onChange(of: proxy.size.height) { _, newHeight in height.wrappedValue = newHeight }
            }
        }
    }

    /// The Mac chrome inset and the reveal room share one top margin.
    func overlayRevealMargins(top: CGFloat, bottom: CGFloat, chromeInset: CGFloat) -> some View {
        #if os(macOS)
        calendarScrollContentInset(chromeInset + top)
            .contentMargins(.bottom, bottom, for: .scrollContent)
        #else
        contentMargins(.top, top, for: .scrollContent)
            .contentMargins(.bottom, bottom, for: .scrollContent)
        #endif
    }
}

#if os(macOS)
private struct DayAllDayFloatingHost<Content: View>: NSViewRepresentable {
    var content: Content

    func makeNSView(context: Context) -> NSHostingView<Content> {
        NSHostingView(rootView: content)
    }

    func updateNSView(_ view: NSHostingView<Content>, context: Context) {
        view.rootView = content
    }
}

extension View {
    func macHorizontalScrollNavigation(
        isEnabled: Bool = true,
        threshold: CGFloat = 50,
        onNavigate: @escaping (Int) -> Void
    ) -> some View {
        background(
            MacHorizontalScrollNavigationView(
                isEnabled: isEnabled,
                threshold: threshold,
                onNavigate: onNavigate
            )
        )
    }
}

private struct MacHorizontalScrollNavigationView: NSViewRepresentable {
    var isEnabled: Bool
    var threshold: CGFloat
    var onNavigate: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isEnabled: isEnabled,
            threshold: threshold,
            onNavigate: onNavigate
        )
    }

    func makeNSView(context: Context) -> PassthroughScrollTrackingView {
        let view = PassthroughScrollTrackingView()
        context.coordinator.view = view
        context.coordinator.startMonitoringIfNeeded()
        return view
    }

    func updateNSView(_ nsView: PassthroughScrollTrackingView, context: Context) {
        context.coordinator.view = nsView
        context.coordinator.isEnabled = isEnabled
        context.coordinator.threshold = threshold
        context.coordinator.onNavigate = onNavigate

        if !isEnabled {
            context.coordinator.resetAccumulator()
        }

        context.coordinator.startMonitoringIfNeeded()
    }

    static func dismantleNSView(
        _ nsView: PassthroughScrollTrackingView,
        coordinator: Coordinator
    ) {
        coordinator.stopMonitoring()
    }

    final class Coordinator {
        weak var view: NSView?
        var isEnabled: Bool
        var threshold: CGFloat
        var onNavigate: (Int) -> Void

        private var monitor: Any?
        private var accumulatedHorizontalScroll: CGFloat = 0
        private var hasTriggeredNavigation = false
        private var resetWorkItem: DispatchWorkItem?
        private let resetDelay: TimeInterval = 0.35

        init(
            isEnabled: Bool,
            threshold: CGFloat,
            onNavigate: @escaping (Int) -> Void
        ) {
            self.isEnabled = isEnabled
            self.threshold = threshold
            self.onNavigate = onNavigate
        }

        deinit {
            stopMonitoring()
        }

        func startMonitoringIfNeeded() {
            guard monitor == nil else {
                return
            }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.handleScrollWheel(event)
                return event
            }
        }

        func stopMonitoring() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }

            monitor = nil
            resetWorkItem?.cancel()
            resetWorkItem = nil
        }

        func resetAccumulator() {
            accumulatedHorizontalScroll = 0
            hasTriggeredNavigation = false
            resetWorkItem?.cancel()
            resetWorkItem = nil
        }

        private func handleScrollWheel(_ event: NSEvent) {
            guard isEnabled,
                  let view,
                  let window = view.window,
                  event.window === window else {
                return
            }

            let location = view.convert(event.locationInWindow, from: nil)
            guard view.bounds.contains(location) else {
                return
            }

            if event.phase == .began || event.phase == .mayBegin {
                resetAccumulator()
            }

            let deltaX = CGFloat(event.scrollingDeltaX)
            let deltaY = CGFloat(event.scrollingDeltaY)

            guard abs(deltaX) > abs(deltaY), deltaX != 0 else {
                scheduleReset()
                return
            }

            accumulatedHorizontalScroll += deltaX
            scheduleReset()

            guard !hasTriggeredNavigation,
                  abs(accumulatedHorizontalScroll) >= threshold else {
                return
            }

            hasTriggeredNavigation = true
            onNavigate(accumulatedHorizontalScroll > 0 ? -1 : 1)
        }

        private func scheduleReset() {
            resetWorkItem?.cancel()

            let workItem = DispatchWorkItem { [weak self] in
                self?.resetAccumulator()
            }

            resetWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + resetDelay, execute: workItem)
        }
    }

    final class PassthroughScrollTrackingView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}
#endif
