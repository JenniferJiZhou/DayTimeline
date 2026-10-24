import CoreData
import SwiftData
import SwiftUI

enum RootNavigationTab: Hashable {
    case calendar
    case timer
    case tasks
    case stats
}

struct RootView: View {
    let store: CalendarStore
    let matrixStore: MatrixStore
    @State private var sessionInteraction: TimelineSessionInteraction
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var selectedTab: RootNavigationTab = .calendar
    @State private var activeSheet: RootSheet?
    @State private var isFocusTimerMinimized = false
    @State private var isShowingFocusTimerSheet = false
    @State private var isShowingRegularTimerCompletion = false
    @State private var matrixBoundaryRefreshTask: Task<Void, Never>?
    @AppStorage(CustomAppearancePreferences.categoryThemeKey)
    private var categoryThemeRawValue = CategoryTheme.default.rawValue
    @Query(sort: \PersistedActiveTimer.updatedAt, order: .reverse)
    private var persistedTimers: [PersistedActiveTimer]
    @Query(sort: \PersistedSharedFocusSession.updatedAt, order: .reverse)
    private var sharedFocusSessions: [PersistedSharedFocusSession]
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var personalTaskItems: [PersistedPersonalTaskItem]
    #if os(iOS)
    @Query(sort: \PersistedPendingAppSession.updatedAt, order: .reverse)
    private var pendingAppCaptureSessions: [PersistedPendingAppSession]
    @State private var appCaptureActivationID = UUID()
    @State private var hasPresentedAppCaptureInboxThisActivation = false
    @State private var appCaptureWasBackgrounded = true
    @State private var plannedEventReviewActivationID = UUID()
    @State private var presentedPlannedEventReviewKeys: Set<String> = []
    @State private var requestedPlannedEventReviewKey: String?
    @State private var plannedEventReviewResolutionTracker = PlannedEventReviewResolutionTracker()
    @State private var plannedEventReviewNotificationRequestID = UUID()
    @State private var rootSheetHandoff = SheetHandoffGate()
    #endif

    init(store: CalendarStore, matrixStore: MatrixStore) {
        self.store = store
        self.matrixStore = matrixStore
        _sessionInteraction = State(initialValue: TimelineSessionInteraction(store: store))
    }

    var body: some View {
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        TabView(selection: $selectedTab) {
            NavigationStack {
                TimelineRootView(
                    store: store,
                    onCreateEntry: { request in
                        activeSheet = .addEntry(request)
                    },
                    onSelectItem: { item in
                        activeSheet = .editItem(item)
                    }
                )
            }
            .rootSettingsToolbar(isHiddenOnCompactWidth: true) {
                activeSheet = .settings
            }
            .tabItem {
                Label("Calendar", systemImage: "calendar")
            }
            .tag(RootNavigationTab.calendar)

            NavigationStack {
                TimerView(
                    store: store,
                    isFocusTimerMinimized: $isFocusTimerMinimized
                )
            }
            .rootSettingsToolbar(isHiddenOnCompactWidth: true) {
                activeSheet = .settings
            }
            .tabItem {
                Label("Timer", systemImage: "timer")
            }
            .tag(RootNavigationTab.timer)

            NavigationStack {
                TasksView(store: store, matrixStore: matrixStore)
            }
            .rootSettingsToolbar(isHiddenOnCompactWidth: true) {
                activeSheet = .settings
            }
            .tabItem {
                Label("Tasks", systemImage: "checklist")
            }
            .tag(RootNavigationTab.tasks)

            NavigationStack {
                StatsView(store: store)
            }
            .rootSettingsToolbar(isHiddenOnCompactWidth: true) {
                activeSheet = .settings
            }
            .tabItem {
                Label("Stats", systemImage: "chart.bar.fill")
            }
            .tag(RootNavigationTab.stats)
        }
        .calendarWindowToolbarSurface(isCalendarActive: selectedTab == .calendar)
        .animation(.easeInOut(duration: 0.18), value: categoryThemeRawValue)
        .timelineSessionFeedback(sessionInteraction)
        .environment(sessionInteraction)
        .sheet(item: $activeSheet, onDismiss: rootSheetDidDismiss) { sheet in
            NavigationStack {
                rootSheetView(for: sheet)
                    .calendarControlTint(isEnabled: selectedTab == .calendar)
            }
            .environment(sessionInteraction)
            #if os(iOS)
            .onAppear {
                rootSheetHandoff.sheetAppeared()
            }
            #endif
        }
        .sheet(isPresented: focusTimerSheetBinding) {
            if let timer = activeFocusTimer {
                ActiveTimerContainerView(
                    store: store,
                    timer: timer,
                    onMinimize: {
                        isFocusTimerMinimized = true
                        isShowingFocusTimerSheet = false
                    }
                )
                .interactiveDismissDisabled()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if shouldShowCompactPhoneTimerBar,
               let timer = activeTopTimer {
                CompactPhoneTimerBar(
                    timer: timer,
                    iconName: islandIconName(for: timer),
                    onOpen: openActiveTimerFromTopPill,
                    onTogglePause: {
                        if timer.mode == .focus {
                            let action: SharedFocusSessionAction = timer.focusState == .paused ? .resume : .pause
                            SharedFocusCoordinator.transition(timer, action: action, in: modelContext)
                        } else {
                            timer.togglePause(at: Date())
                            saveModelChanges()
                        }
                    },
                    onFinish: {
                        if timer.mode == .focus {
                            SharedFocusCoordinator.transition(timer, action: .finish, in: modelContext)
                        } else {
                            timer.complete(at: Date())
                            saveModelChanges()
                        }
                        if timer.mode == .focus {
                            isFocusTimerMinimized = false
                            isShowingFocusTimerSheet = true
                        } else {
                            selectedTab = .timer
                            isShowingRegularTimerCompletion = true
                        }
                    }
                )
            } else if shouldShowBottomTimerBars {
                VStack(spacing: 0) {
                    RegularTimerCompactBar(store: store)
                    FocusTimerMiniBar(
                        isMinimized: $isFocusTimerMinimized,
                        onExpand: {
                            isFocusTimerMinimized = false
                            isShowingFocusTimerSheet = true
                        },
                        onFinish: {
                            isFocusTimerMinimized = false
                            isShowingFocusTimerSheet = true
                        }
                    )
                }
            }
        }
        .overlay(alignment: .top) {
            #if os(iOS)
            if shouldShowTopTimerPill,
               let timer = activeTopTimer {
                GeometryReader { proxy in
                    ActiveTimerTopPillView(
                        timer: timer,
                        iconName: islandIconName(for: timer),
                        width: islandWidth(in: proxy),
                        onTick: { timer, date in
                            completeTopTimerCountdownIfNeeded(for: timer, at: date)
                        }
                    ) {
                        openActiveTimerFromTopPill()
                    }
                    .position(
                        x: proxy.size.width / 2,
                        y: islandCenterY(in: proxy)
                    )
                }
                .ignoresSafeArea(edges: .top)
                .zIndex(20)
            }
            #endif
        }
        .overlay(alignment: .topTrailing) {
            #if os(iOS)
            if shouldShowSharedCompactSettingsButton {
                sharedCompactSettingsButton
                    .padding(.trailing, 14)
                    .padding(.top, 8)
                    .zIndex(30)
            }
            #endif
        }
        .sheet(isPresented: $isShowingRegularTimerCompletion) {
            if let timer = activeRegularTimerForCompletion {
                TimerCompletionView(store: store, timer: timer)
                    .interactiveDismissDisabled()
            }
        }
        .onAppear {
            let start = StartupPerformance.begin("RootView.appear")
            defer { StartupPerformance.end("RootView.appear", since: start) }
            store.refreshFromPersistentStoreIfStale()
            matrixStore.refresh()
            scheduleMatrixBoundaryRefresh()
            if DayTimelineCommandInbox.processPending(in: modelContext.container) {
                store.refreshFromPersistentStore()
            }
            SharedFocusCoordinator.reconcile(sharedFocusSessions, localTimers: persistedTimers, in: modelContext)
            reconcileFocusAppBlocking()
            resetFocusTimerMinimizedStateIfNeeded()
            presentFocusTimerIfNeeded()
            syncTimerLiveActivity()
            #if os(iOS)
            beginAppCapturePresentationCycle()
            beginPlannedEventReviewCycle()
            #endif
        }
        .onOpenURL { url in
            guard url.scheme == "daytimeline", url.host == "command" else { return }
            DayTimelineCommandInbox.processPending(in: modelContext.container)
            store.refreshFromPersistentStore()
            matrixStore.refresh()
            scheduleMatrixBoundaryRefresh()
        }
        .onChange(of: activeFocusTimerStateKey) { _, _ in
            if scenePhase == .active {
                reconcileFocusAppBlocking()
            }
            resetFocusTimerMinimizedStateIfNeeded()
            presentFocusTimerIfNeeded()
        }
        .onChange(of: isFocusTimerMinimized) { _, _ in
            presentFocusTimerIfNeeded()
        }
        .onChange(of: timerLiveActivityStateKey) { _, _ in
            presentRegularTimerCompletionIfNeeded()
            syncTimerLiveActivity()
        }
        .onChange(of: sharedFocusStateKey) { _, _ in
            SharedFocusCoordinator.reconcile(sharedFocusSessions, localTimers: persistedTimers, in: modelContext)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                let start = StartupPerformance.begin("RootView.foreground")
                defer { StartupPerformance.end("RootView.foreground", since: start) }
                store.refreshFromPersistentStoreIfStale()
                matrixStore.refresh()
                scheduleMatrixBoundaryRefresh()
                reconcileFocusAppBlocking()
                syncTimerLiveActivity()
            } else {
                cancelMatrixBoundaryRefresh()
            }
        }
        .onChange(of: matrixStore.periods) { _, _ in
            scheduleMatrixBoundaryRefresh()
        }
        .onReceive(
            // Posted at local midnight (and on large clock changes), possibly off
            // the main thread. Roll "today" over even when nothing else changes.
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
                .receive(on: DispatchQueue.main)
        ) { _ in
            store.invalidateDeadlineProjection()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .lifeCategoriesEdited)
        ) { _ in
            store.refreshFromPersistentStore()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
        ) { _ in
            if scenePhase == .active {
                store.invalidateDeadlineProjection()
                matrixStore.refresh()
                scheduleMatrixBoundaryRefresh()
            }
        }
        #if os(iOS)
        .onReceive(
            NotificationCenter.default.publisher(for: .focusAppBlockingPreferencesChanged)
        ) { _ in
            reconcileFocusAppBlocking()
        }
        #endif
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSPersistentCloudKitContainer.eventChangedNotification
            )
        ) { notification in
            guard let event = notification.userInfo?[
                NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            ] as? NSPersistentCloudKitContainer.Event,
                event.type == .import,
                event.endDate != nil,
                event.succeeded
            else {
                return
            }

            store.refreshFromPersistentStore()
            matrixStore.refresh()
            scheduleMatrixBoundaryRefresh()
        }
        .onDisappear(perform: cancelMatrixBoundaryRefresh)
        #if os(iOS)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                appCaptureWasBackgrounded = true
            case .active where appCaptureWasBackgrounded:
                beginAppCapturePresentationCycle()
                beginPlannedEventReviewCycle()
            case .active:
                refreshPlannedEventReviewNotifications()
                schedulePlannedEventReviewIfNeeded(delay: 0.1)
                scheduleAppCaptureInboxIfNeeded(delay: 0.15)
            default:
                break
            }
        }
        .onChange(of: appCaptureConfirmableStateKey) { _, _ in
            scheduleAppCaptureInboxIfNeeded(delay: 0.15)
        }
        .onChange(of: plannedEventReviewStateKey) { _, _ in
            refreshPlannedEventReviewNotifications()
            schedulePlannedEventReviewIfNeeded(delay: 0.15)
        }
        .onChange(of: activeSheet == nil) { _, isCleared in
            // A sheet that never finishes dismissing must not block automatic
            // cards for good.
            guard isCleared, rootSheetHandoff.isSheetOnScreen else {
                return
            }
            let token = rootSheetHandoff.dismissalRequested()
            DispatchQueue.main.asyncAfter(deadline: .now() + SheetHandoffGate.dismissalTimeout) {
                rootSheetHandoff.dismissalTimedOut(token)
            }
        }
        // The one path that presents the next automatic card: it runs once the
        // previous sheet has finished dismissing, not while it animates out.
        .onChange(of: isAppCapturePresentationBlocked) { _, isBlocked in
            if !isBlocked {
                schedulePlannedEventReviewIfNeeded(delay: 0.15)
                scheduleAppCaptureInboxIfNeeded(delay: 0.35)
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .plannedEventLogActualRequested)
        ) { notification in
            let reviewKey = PlannedEventReviewLedger.takeRequestedLogActualKey()
                ?? LocalNotificationService.plannedEventReviewKey(from: notification)
            guard let reviewKey else {
                return
            }

            requestedPlannedEventReviewKey = reviewKey
            presentedPlannedEventReviewKeys.remove(reviewKey)
            schedulePlannedEventReviewIfNeeded(delay: 0.1)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .plannedEventReviewStateChanged)
        ) { _ in
            refreshPlannedEventReviewNotifications()
            schedulePlannedEventReviewIfNeeded(delay: 0.1)
        }
        #endif
    }

    @ViewBuilder
    private func rootSheetView(for sheet: RootSheet) -> some View {
        switch sheet {
        case let .addEntry(request):
            AddItemView(
                store: store,
                request: request,
                onFinish: closeActiveSheet,
                onCancel: closeActiveSheet
            )
        case let .editItem(item):
            switch item {
            case let .actualSession(id):
                if let session = store.actualSession(id: id) {
                    EditActualSessionView(store: store, session: session)
                } else {
                    MissingTimelineItemView()
                }
            case let .scheduledEvent(id, occurrence):
                if let event = store.scheduledEvent(id: id) {
                    EditScheduledEventView(
                        store: store,
                        event: event,
                        occurrenceContext: occurrence
                    )
                } else {
                    MissingTimelineItemView()
                }
            }
        case .settings:
            settingsSheet
        #if os(iOS)
        case let .plannedEventActual(draft):
            LogActualDialogView(
                store: store,
                draft: draft,
                categories: store.categories,
                onCancel: {
                    finishPlannedEventReview(draft: draft)
                },
                onSkip: {
                    skipPlannedEventReview(draft: draft)
                },
                onLog: { title, category, startTime, endTime, locationName, note, projectProgressText, linkedItemSelection, offTask in
                    logPlannedEventActual(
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
            // The next plan's sheet can reuse this one's view while the old one
            // is still dismissing; a new identity resets the form's fields.
            .id(draft.id)
            .presentationDetents([.height(560), .large])
            .presentationDragIndicator(.visible)
        case .appCaptureInbox:
            AppCaptureInboxView(store: store, onClose: closeActiveSheet)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        #endif
        }
    }

    @ViewBuilder
    private var settingsSheet: some View {
        let content = SettingsView(store: store, onClose: closeActiveSheet)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)

        #if os(iOS)
        if horizontalSizeClass == .compact {
            content
        } else {
            content
                .frame(minWidth: 560, idealWidth: 680, minHeight: 560, idealHeight: 680)
        }
        #else
        content
            .frame(minWidth: 560, idealWidth: 680, minHeight: 560, idealHeight: 680)
        #endif
    }

    private func closeActiveSheet() {
        activeSheet = nil
    }

    private func rootSheetDidDismiss() {
        #if os(iOS)
        rootSheetHandoff.sheetDidDismiss()
        #endif
    }

    #if os(iOS)
    private var plannedEventReviewCandidates: [ScheduledEventOccurrence] {
        let now = Date()
        let ledger = PlannedEventReviewLedger.snapshot()

        return unloggedPlannedEventOccurrences(
            in: PlannedEventReviewSelection.candidateInterval(now: now),
            now: now
        )
            .filter { occurrence in
                let reviewKey = LocalNotificationService.plannedEventReviewKey(
                    eventID: occurrence.event.id,
                    occurrenceStartTime: occurrence.occurrenceStartTime
                )
                return !occurrence.event.isAllDay
                    && occurrence.occurrenceEndTime <= now
                    && !ledger.isSkipped(
                        eventID: occurrence.event.id,
                        occurrenceStartTime: occurrence.occurrenceStartTime
                    )
                    && !ledger.isLogged(reviewKey: reviewKey)
                    && !plannedEventReviewResolutionTracker.isProcessing(reviewKey)
                    && !presentedPlannedEventReviewKeys.contains(reviewKey)
            }
            .sorted { lhs, rhs in
                let lhsKey = LocalNotificationService.plannedEventReviewKey(
                    eventID: lhs.event.id,
                    occurrenceStartTime: lhs.occurrenceStartTime
                )
                let rhsKey = LocalNotificationService.plannedEventReviewKey(
                    eventID: rhs.event.id,
                    occurrenceStartTime: rhs.occurrenceStartTime
                )
                if lhsKey == requestedPlannedEventReviewKey {
                    return true
                }
                if rhsKey == requestedPlannedEventReviewKey {
                    return false
                }
                return lhs.occurrenceEndTime > rhs.occurrenceEndTime
            }
    }

    /// What `scheduledEventOccurrencesForNormalTimeline(in: interval)` answers,
    /// read through the day-aligned review window so the store's caches are
    /// reused instead of missing on every call.
    private func unloggedPlannedEventOccurrences(
        in interval: DateInterval,
        now: Date
    ) -> [ScheduledEventOccurrence] {
        let window = PlannedEventReviewSelection.storeWindow(now: now)
        return PlannedEventReviewSelection.unloggedOccurrences(
            in: interval,
            occurrences: store.scheduledEventOccurrences(in: window),
            loggedPlanSessions: store.actualSessionsLoggingPlans(startingIn: window)
        )
    }

    private var plannedEventReviewStateKey: String {
        let scheduledState = store.scheduledEvents.map { event in
            let excluded = event.excludedOccurrenceStartTimes
                .map { String($0.timeIntervalSinceReferenceDate) }
                .joined(separator: ",")
            return [
                event.id.uuidString,
                event.title,
                String(event.startTime.timeIntervalSinceReferenceDate),
                String(event.endTime.timeIntervalSinceReferenceDate),
                String(event.isAllDay),
                event.repeatRule.rawValue,
                event.repeatEndDate.map { String($0.timeIntervalSinceReferenceDate) } ?? "",
                excluded,
                event.archivedAt.map { String($0.timeIntervalSinceReferenceDate) } ?? "",
                (event.archivedOccurrenceStartTimes ?? []).map { String($0.timeIntervalSinceReferenceDate) }.joined(separator: ","),
            ].joined(separator: "|")
        }
        .joined(separator: ";")

        // Only plan occurrences that can still get a check-in notification matter:
        // from the start of yesterday to a year ahead, aligned to the day so the
        // read is reused for the whole day.
        let dayStart = store.timeContext.dayStart
        let reviewWindow = DateInterval(
            start: dayStart.addingTimeInterval(-24 * 60 * 60),
            end: Calendar.current.date(byAdding: .year, value: 1, to: dayStart) ?? dayStart
        )
        let loggedState = store.actualSessionsLoggingPlans(startingIn: reviewWindow).compactMap { session -> String? in
            guard let eventID = session.linkedScheduledEventId,
                  let occurrenceStart = session.plannedOccurrenceStartTime
            else {
                return nil
            }
            return LocalNotificationService.plannedEventReviewKey(
                eventID: eventID,
                occurrenceStartTime: occurrenceStart
            )
        }
        .joined(separator: ";")

        return scheduledState + "#" + loggedState
    }

    private var appCaptureConfirmableSessions: [PersistedPendingAppSession] {
        pendingAppCaptureSessions.filter {
            $0.state == .ready && $0.endAt != nil
        }
    }

    private var appCaptureConfirmableStateKey: String {
        appCaptureConfirmableSessions
            .map {
                "\($0.id.uuidString)|\($0.stateRawValue)|\($0.updatedAt.timeIntervalSinceReferenceDate)"
            }
            .joined(separator: ";")
    }

    private var isAppCapturePresentationBlocked: Bool {
        activeSheet != nil
            || rootSheetHandoff.isSheetOnScreen
            || isShowingFocusTimerSheet
            || isShowingRegularTimerCompletion
    }

    private func beginPlannedEventReviewCycle() {
        let activationID = UUID()
        plannedEventReviewActivationID = activationID
        presentedPlannedEventReviewKeys.removeAll()
        if let requestedReviewKey = PlannedEventReviewLedger.takeRequestedLogActualKey() {
            requestedPlannedEventReviewKey = requestedReviewKey
        }
        PlannedEventReviewLedger.purgeEntries(
            endingBefore: Date().addingTimeInterval(-30 * 24 * 60 * 60)
        )
        refreshPlannedEventReviewNotifications()
        schedulePlannedEventReviewIfNeeded(for: activationID, delay: 0.25)
    }

    private func schedulePlannedEventReviewIfNeeded(
        for activationID: UUID? = nil,
        delay: TimeInterval
    ) {
        let expectedActivationID = activationID ?? plannedEventReviewActivationID
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard expectedActivationID == plannedEventReviewActivationID,
                  scenePhase == .active,
                  !isAppCapturePresentationBlocked,
                  let occurrence = plannedEventReviewCandidates.first
            else {
                return
            }

            let reviewKey = LocalNotificationService.plannedEventReviewKey(
                eventID: occurrence.event.id,
                occurrenceStartTime: occurrence.occurrenceStartTime
            )
            presentedPlannedEventReviewKeys.insert(reviewKey)
            if requestedPlannedEventReviewKey == reviewKey {
                requestedPlannedEventReviewKey = nil
            }
            activeSheet = .plannedEventActual(.scheduledOccurrence(occurrence))
        }
    }

    /// Appearing, becoming active, store reloads and review changes often arrive
    /// together; the year of notifications is projected once, after the last.
    private func refreshPlannedEventReviewNotifications() {
        let requestID = UUID()
        plannedEventReviewNotificationRequestID = requestID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard requestID == plannedEventReviewNotificationRequestID else {
                return
            }
            projectPlannedEventReviewNotifications()
        }
    }

    private func projectPlannedEventReviewNotifications() {
        let start = StartupPerformance.begin("ReviewNotifications.project")
        defer { StartupPerformance.end("ReviewNotifications.project", since: start) }
        let now = Date()
        guard let interval = PlannedEventReviewSelection.notificationInterval(now: now) else {
            return
        }

        let ledger = PlannedEventReviewLedger.snapshot()
        let notifications = unloggedPlannedEventOccurrences(in: interval, now: now)
        .filter { occurrence in
            !occurrence.event.isAllDay
                && occurrence.occurrenceEndTime > now
                && !ledger.isSkipped(
                    eventID: occurrence.event.id,
                    occurrenceStartTime: occurrence.occurrenceStartTime
                )
        }
        .map { occurrence in
            PlannedEventReviewNotification(
                eventID: occurrence.event.id,
                title: occurrence.event.title,
                occurrenceStartTime: occurrence.occurrenceStartTime,
                occurrenceEndTime: occurrence.occurrenceEndTime
            )
        }

        Task {
            await LocalNotificationService.replacePlannedEventReviewNotifications(
                with: notifications
            )
        }
    }

    // Closing a review sheet presents the next one through the unblocked
    // presentation path, after the dismissal finishes.
    private func finishPlannedEventReview(draft: LogActualDraft) {
        activeSheet = nil
    }

    private func skipPlannedEventReview(draft: LogActualDraft) {
        PlannedEventReviewLedger.skip(
            eventID: draft.eventID,
            occurrenceStartTime: draft.plannedOccurrenceStartTime,
            occurrenceEndTime: draft.plannedOccurrenceEndTime
        )
        activeSheet = nil
        refreshPlannedEventReviewNotifications()
    }

    private func logPlannedEventActual(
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

        let reviewKey = LocalNotificationService.plannedEventReviewKey(
            eventID: draft.eventID,
            occurrenceStartTime: draft.plannedOccurrenceStartTime
        )
        guard plannedEventReviewResolutionTracker.begin(reviewKey) else {
            return
        }

        let didSave = store.addActualSession(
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
        plannedEventReviewResolutionTracker.finish(reviewKey, didSave: didSave)
        guard didSave else {
            return
        }

        store.addProjectProgressEntry(
            for: linkedItemSelection,
            text: projectProgressText,
            at: endTime
        )

        activeSheet = nil
        refreshPlannedEventReviewNotifications()
    }

    private func beginAppCapturePresentationCycle() {
        store.purgeExpiredAppCaptureReviews()
        let activationID = UUID()
        appCaptureActivationID = activationID
        hasPresentedAppCaptureInboxThisActivation = false
        appCaptureWasBackgrounded = false
        scheduleAppCaptureInboxIfNeeded(for: activationID, delay: 0.7)
    }

    private func scheduleAppCaptureInboxIfNeeded(
        for activationID: UUID? = nil,
        delay: TimeInterval
    ) {
        let expectedActivationID = activationID ?? appCaptureActivationID
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard expectedActivationID == appCaptureActivationID,
                  scenePhase == .active,
                  !hasPresentedAppCaptureInboxThisActivation,
                  !isAppCapturePresentationBlocked,
                  !appCaptureConfirmableSessions.isEmpty
            else {
                return
            }

            hasPresentedAppCaptureInboxThisActivation = true
            activeSheet = .appCaptureInbox
        }
    }
    #endif

    private var activeFocusTimer: PersistedActiveTimer? {
        guard let activeTimer = PersistedActiveTimer.activeTimer(in: persistedTimers),
              activeTimer.mode == .focus
        else {
            return nil
        }

        return activeTimer
    }

    private var activeTopTimer: PersistedActiveTimer? {
        guard let activeTimer = PersistedActiveTimer.activeTimer(in: persistedTimers)
        else {
            return nil
        }

        switch activeTimer.focusState {
        case .running, .paused:
            return activeTimer
        case .idle, .completed:
            return nil
        }
    }

    private var activeRegularTimerForCompletion: PersistedActiveTimer? {
        guard let activeTimer = PersistedActiveTimer.activeTimer(in: persistedTimers),
              activeTimer.mode == .regular
        else {
            return nil
        }

        return activeTimer
    }

    private var shouldShowTopTimerPill: Bool {
        false
    }

    private var shouldShowBottomTimerBars: Bool {
        #if os(iOS)
        horizontalSizeClass != .compact
        #else
        true
        #endif
    }

    private var shouldShowCompactPhoneTimerBar: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
            && activeTopTimer != nil
            && (selectedTab != .timer || isFocusTimerMinimized)
        #else
        false
        #endif
    }

    private var shouldShowSharedCompactSettingsButton: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    #if os(iOS)
    private var sharedCompactSettingsButton: some View {
        Button {
            activeSheet = .settings
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 34, height: 34)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
    }

    private func islandWidth(in proxy: GeometryProxy) -> CGFloat {
        min(270, max(230, proxy.size.width * 0.64))
    }

    private func islandCenterY(in proxy: GeometryProxy) -> CGFloat {
        let topInset = proxy.safeAreaInsets.top
        guard topInset > 0 else {
            return 27
        }

        return min(30, max(24, topInset * 0.48))
    }
    #endif

    private var activeFocusTimerStateKey: String {
        guard let activeFocusTimer else {
            return "none"
        }

        return "\(activeFocusTimer.idValue)-\(activeFocusTimer.stateRawValue)"
    }

    private var timerLiveActivityStateKey: String {
        guard let timer = PersistedActiveTimer.activeTimer(in: persistedTimers) else {
            return "none"
        }

        return [
            timer.idValue,
            timer.stateRawValue,
            timer.updatedAt.timeIntervalSinceReferenceDate.description,
            timer.title,
            timer.categorySymbolName ?? "",
            timer.linkedTaskId ?? "",
        ].joined(separator: "|")
    }

    private var sharedFocusStateKey: String {
        sharedFocusSessions.map {
            "\($0.idValue)-\($0.revision)-\($0.stateRawValue)"
        }.joined(separator: "|")
    }

    private var focusTimerSheetBinding: Binding<Bool> {
        Binding {
            isShowingFocusTimerSheet && activeFocusTimer != nil
        } set: { isPresented in
            if !isPresented {
                isShowingFocusTimerSheet = false
            }
        }
    }

    private func resetFocusTimerMinimizedStateIfNeeded() {
        guard let activeFocusTimer,
              activeFocusTimer.focusState != .completed
        else {
            isFocusTimerMinimized = false
            return
        }
    }

    private func presentFocusTimerIfNeeded() {
        guard let activeFocusTimer else {
            isShowingFocusTimerSheet = false
            return
        }

        if activeFocusTimer.focusState == .completed {
            isFocusTimerMinimized = false
            isShowingFocusTimerSheet = true
            return
        }

        if isFocusTimerMinimized {
            isShowingFocusTimerSheet = false
            return
        }

        isShowingFocusTimerSheet = true
    }

    private func presentRegularTimerCompletionIfNeeded() {
        guard let timer = PersistedActiveTimer.activeTimer(in: persistedTimers),
              timer.mode == .regular,
              timer.focusState == .completed
        else {
            return
        }

        selectedTab = .timer
        isShowingRegularTimerCompletion = true
    }

    private func syncTimerLiveActivity() {
        #if os(iOS)
        let timer = PersistedActiveTimer.activeTimer(in: persistedTimers)
        let title = timer.map(liveActivityTitle(for:))
        let symbolName = timer.map(islandIconName(for:))

        Task {
            await TimerLiveActivityManager.reconcile(
                timer: timer,
                title: title,
                symbolName: symbolName
            )
        }
        #endif
    }

    #if os(iOS)
    private func liveActivityTitle(for timer: PersistedActiveTimer) -> String {
        if let linkedTitle = linkedDisplayMetadata(for: timer).map(\.title),
           !linkedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return linkedTitle
        }

        return TimerLiveActivityManager.displayTitle(for: timer)
    }
    #endif

    private func openActiveTimerFromTopPill() {
        guard let activeTimer = activeTopTimer else {
            return
        }

        selectedTab = .timer

        if activeTimer.mode == .focus {
            isFocusTimerMinimized = false
            isShowingFocusTimerSheet = true
        }
    }

    private func islandIconName(for timer: PersistedActiveTimer) -> String {
        if let linkedSymbolName = linkedDisplayMetadata(for: timer).map(\.symbolName) {
            return linkedSymbolName
        }

        if let categorySymbolName = nonEmptyString(timer.categorySymbolName) {
            return categorySymbolName
        }

        switch timer.focusMode {
        case .stopwatch:
            return timer.mode == .focus ? "target" : "timer"
        case .countdown:
            return "hourglass"
        }
    }

    private func linkedDisplayMetadata(for timer: PersistedActiveTimer) -> LinkedTaskDisplayMetadata? {
        LinkedTaskDisplayResolver.metadata(
            kind: LinkedTimeBlockItemKind(rawValue: timer.linkedTaskKindRaw ?? ""),
            id: timer.linkedTaskId,
            titleSnapshot: timer.linkedTaskTitleSnapshot,
            categoryNameSnapshot: timer.linkedTaskCategoryNameSnapshot,
            personalTaskItems: personalTaskItems,
            lifeCategories: store.categories
        )
    }

    private func completeTopTimerCountdownIfNeeded(for timer: PersistedActiveTimer, at date: Date) {
        guard shouldShowTopTimerPill,
              timer.focusMode == .countdown,
              timer.focusState == .running,
              let remainingSeconds = timer.remainingSeconds(at: date),
              remainingSeconds <= 0
        else {
            return
        }

        let completionDate = date.addingTimeInterval(remainingSeconds)
        if timer.mode == .focus {
            SharedFocusCoordinator.transition(timer, action: .finish, at: completionDate, in: modelContext)
        } else {
            timer.complete(at: completionDate)
            saveModelChanges()
        }

        if timer.mode == .focus {
            isFocusTimerMinimized = false
            isShowingFocusTimerSheet = true
        } else {
            isShowingRegularTimerCompletion = true
        }
    }

    private func reconcileFocusAppBlocking(at date: Date = Date()) {
        #if os(iOS)
        if let timer = activeFocusTimer,
           timer.focusMode == .countdown,
           timer.focusState == .running,
           let remainingSeconds = timer.remainingSeconds(at: date),
           remainingSeconds <= 0 {
            SharedFocusCoordinator.transition(
                timer,
                action: .finish,
                at: date.addingTimeInterval(remainingSeconds),
                in: modelContext
            )
            isFocusTimerMinimized = false
            isShowingFocusTimerSheet = true
        }

        StartupPerformance.measure("FocusAppBlocking.reconcile") {
            FocusAppBlockingCoordinator.reconcile(
                timer: PersistedActiveTimer.activeTimer(in: persistedTimers),
                now: date
            )
        }
        #endif
    }

    private func scheduleMatrixBoundaryRefresh(now: Date = .now) {
        cancelMatrixBoundaryRefresh()
        guard scenePhase == .active,
              let delay = MatrixBoundaryRefreshPolicy.delayUntilNextBoundary(
                  now: now,
                  periods: matrixStore.periods
              )
        else {
            return
        }

        let maximumDelay = TimeInterval(UInt64.max) / 1_000_000_000
        let nanoseconds = UInt64(min(max(0, delay), maximumDelay) * 1_000_000_000)
        matrixBoundaryRefreshTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: nanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            matrixBoundaryRefreshTask = nil
            let boundaryNow = Date.now
            matrixStore.refresh(now: boundaryNow)
            scheduleMatrixBoundaryRefresh(now: boundaryNow)
        }
    }

    private func cancelMatrixBoundaryRefresh() {
        matrixBoundaryRefreshTask?.cancel()
        matrixBoundaryRefreshTask = nil
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save active timer changes: \(error)")
        }
    }

    private func nonEmptyString(_ value: String?) -> String? {
        guard let value,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }

        return value
    }
}

private enum RootSheet: Identifiable {
    case addEntry(TimelineAddRequest)
    case editItem(SelectedTimelineItem)
    case settings
    #if os(iOS)
    case plannedEventActual(LogActualDraft)
    case appCaptureInbox
    #endif

    var id: String {
        switch self {
        case let .addEntry(request):
            "add-entry-\(request.id)"
        case let .editItem(item):
            "edit-\(item.id)"
        case .settings:
            "settings"
        #if os(iOS)
        case let .plannedEventActual(draft):
            "planned-event-actual-\(draft.id.uuidString)"
        case .appCaptureInbox:
            "app-capture-inbox"
        #endif
        }
    }
}

private extension View {
    func rootSettingsToolbar(
        isHiddenOnCompactWidth: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        modifier(
            RootSettingsToolbarModifier(
                isHiddenOnCompactWidth: isHiddenOnCompactWidth,
                action: action
            )
        )
    }
}

private struct RootSettingsToolbarModifier: ViewModifier {
    let isHiddenOnCompactWidth: Bool
    let action: () -> Void

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    func body(content: Content) -> some View {
        content.toolbar {
            #if os(iOS)
            if !isHiddenOnCompactWidth || horizontalSizeClass != .compact {
                ToolbarItem(placement: .topBarTrailing) {
                    rootSettingsButton
                }
            }
            #else
            ToolbarItem(placement: .primaryAction) {
                rootSettingsButton
            }
            #endif
        }
    }

    private var rootSettingsButton: some View {
        Button(action: action) {
            Label("Settings", systemImage: "gearshape")
        }
        .labelStyle(.iconOnly)
        .accessibilityLabel("Settings")
    }
}

private struct MissingTimelineItemView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ContentUnavailableView(
            "Item Not Found",
            systemImage: "calendar.badge.exclamationmark",
            description: Text("This timeline item may have already been deleted.")
        )
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    dismiss()
                }
            }
        }
    }
}

private struct ActiveTimerTopPillView: View {
    let timer: PersistedActiveTimer
    let iconName: String
    let width: CGFloat
    let onTick: (PersistedActiveTimer, Date) -> Void
    let onTap: () -> Void

    @State private var now = Date()

    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 20) {
                TimerIslandIconView(iconName: iconName)
                    .frame(width: 34, height: 34)

                Spacer(minLength: 0)
                
                Text(formattedDisplayTime)
                    .font(AppTypography.number(size: 18, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 28)
            .frame(width: width, height: 48)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.96))
            )
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
            )
            .shadow(color: Color.black.opacity(0.18), radius: 8, y: 3)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .onAppear {
            now = Date()
            onTick(timer, now)
        }
        .onReceive(tick) { date in
            now = date
            onTick(timer, date)
        }
    }

    private var formattedDisplayTime: String {
        formattedClock(displayDuration)
    }

    private var displayDuration: TimeInterval {
        switch timer.focusMode {
        case .stopwatch:
            timer.elapsedSeconds(at: now)
        case .countdown:
            timer.remainingSeconds(at: now) ?? 0
        }
    }

    private var accessibilityText: String {
        let modeName = timer.mode == .focus ? "Focus timer" : "Regular timer"
        let stateName = timer.focusState == .paused ? "paused" : "running"
        return "\(modeName) \(formattedDisplayTime), \(stateName)"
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
}

private struct CompactPhoneTimerBar: View {
    let timer: PersistedActiveTimer
    let iconName: String
    let onOpen: () -> Void
    let onTogglePause: () -> Void
    let onFinish: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 11) {
                Button(action: onOpen) {
                    HStack(spacing: 10) {
                        TimerIslandIconView(iconName: iconName)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 26, height: 26)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(displayTitle)
                                .font(AppTypography.text(.caption, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            Text(formattedTime(at: context.date))
                                .font(AppTypography.number(.headline, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Button(action: onTogglePause) {
                    Image(systemName: timer.focusState == .paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .accessibilityLabel(timer.focusState == .paused ? "Resume" : "Pause")

                Button(action: onFinish) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Finish")
            }
            .padding(.leading, 13)
            .padding(.trailing, 9)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.7)
            )
            .shadow(color: .black.opacity(0.1), radius: 9, y: 3)
            .padding(.horizontal, 12)
            .padding(.bottom, 62)
        }
    }

    private var displayTitle: String {
        let title = timer.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty {
            return CategoryNameFormatting.title(title, categoryName: timer.categoryName)
        }

        if let categoryName = timer.categoryName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !categoryName.isEmpty {
            return CategoryNameFormatting.displayName(categoryName)
        }

        return timer.mode == .focus ? "Focus" : "Timer"
    }

    private func formattedTime(at date: Date) -> String {
        let duration: TimeInterval
        switch timer.focusMode {
        case .stopwatch:
            duration = timer.elapsedSeconds(at: date)
        case .countdown:
            duration = timer.remainingSeconds(at: date) ?? 0
        }

        let seconds = max(0, Int(duration.rounded(.down)))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remainingSeconds = seconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        }
        return String(format: "%02d:%02d", minutes, remainingSeconds)
    }
}

private struct TimerIslandIconView: View {
    let iconName: String

    var body: some View {
        Group {
            if isLikelySystemImageName(iconName) {
                Image(systemName: iconName)
                    .font(.system(size: 18, weight: .semibold))
            } else {
                Text(iconName)
                    .font(.system(size: 20, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func isLikelySystemImageName(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return false
        }

        let allowedCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        return trimmed.rangeOfCharacter(from: allowedCharacters.inverted) == nil
    }
}

private struct RegularTimerCompactBar: View {
    let store: CalendarStore

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PersistedActiveTimer.updatedAt, order: .reverse)
    private var persistedTimers: [PersistedActiveTimer]

    @State private var now = Date()
    @State private var isShowingCompletion = false

    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        if let timer = activeRegularTimer {
            bar(for: timer)
                .onAppear {
                    now = Date()
                    completeCountdownIfNeeded(for: timer, at: now)
                }
                .onReceive(tick) { date in
                    now = date
                    completeCountdownIfNeeded(for: timer, at: date)
                }
                .sheet(isPresented: $isShowingCompletion) {
                    if let timer = activeRegularTimer {
                        TimerCompletionView(store: store, timer: timer)
                            .interactiveDismissDisabled()
                    }
                }
        }
    }

    private var activeRegularTimer: PersistedActiveTimer? {
        guard let activeTimer = PersistedActiveTimer.activeTimer(in: persistedTimers),
              activeTimer.mode == .regular
        else {
            return nil
        }

        return activeTimer
    }

    private func bar(for timer: PersistedActiveTimer) -> some View {
        HStack(spacing: 12) {
            Image(systemName: iconName(for: timer))
                .font(.headline)
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("Regular")
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text(formattedDisplayTime(for: timer))
                    .font(AppTypography.number(.headline))
                    .lineLimit(1)
            }

            if !trimmedTitle(for: timer).isEmpty {
                Text(trimmedTitle(for: timer))
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            Button(pauseButtonTitle(for: timer)) {
                timer.togglePause(at: Date())
                saveModelChanges()
            }
            .buttonStyle(.bordered)
            .disabled(timer.focusState == .completed)

            Button(timer.focusState == .completed ? "Save" : "Finish") {
                if timer.focusState != .completed {
                    timer.complete(at: Date())
                    saveModelChanges()
                }
                isShowingCompletion = true
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: 760)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.secondary.opacity(0.16))
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func trimmedTitle(for timer: PersistedActiveTimer) -> String {
        CategoryNameFormatting.title(timer.title, categoryName: timer.categoryName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func pauseButtonTitle(for timer: PersistedActiveTimer) -> String {
        timer.focusState == .paused ? "Resume" : "Pause"
    }

    private func iconName(for timer: PersistedActiveTimer) -> String {
        switch timer.focusMode {
        case .stopwatch:
            "timer"
        case .countdown:
            "hourglass"
        }
    }

    private func formattedDisplayTime(for timer: PersistedActiveTimer) -> String {
        let displaySeconds = max(0, Int(displayDuration(for: timer).rounded(.down)))
        let hours = displaySeconds / 3600
        let minutes = (displaySeconds % 3600) / 60
        let seconds = displaySeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func displayDuration(for timer: PersistedActiveTimer) -> TimeInterval {
        switch timer.focusMode {
        case .stopwatch:
            timer.elapsedSeconds(at: now)
        case .countdown:
            timer.remainingSeconds(at: now) ?? 0
        }
    }

    private func completeCountdownIfNeeded(for timer: PersistedActiveTimer, at date: Date) {
        guard timer.focusMode == .countdown,
              timer.focusState == .running,
              let remainingSeconds = timer.remainingSeconds(at: date),
              remainingSeconds <= 0
        else {
            return
        }

        timer.complete(at: date.addingTimeInterval(remainingSeconds))
        saveModelChanges()
        isShowingCompletion = true
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save regular timer changes: \(error)")
        }
    }
}

private struct FocusTimerMiniBar: View {
    @Binding var isMinimized: Bool
    var onExpand: () -> Void
    var onFinish: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PersistedActiveTimer.updatedAt, order: .reverse)
    private var persistedTimers: [PersistedActiveTimer]

    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        if isMinimized,
           let timer = activeFocusTimer {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                bar(for: timer, at: context.date)
            }
            .onReceive(tick) { date in
                completeCountdownIfNeeded(for: timer, at: date)
            }
        }
    }

    private var activeFocusTimer: PersistedActiveTimer? {
        guard let activeTimer = PersistedActiveTimer.activeTimer(in: persistedTimers),
              activeTimer.mode == .focus
        else {
            return nil
        }

        switch activeTimer.focusState {
        case .running, .paused:
            return activeTimer
        case .idle, .completed:
            return nil
        }
    }

    private func bar(for timer: PersistedActiveTimer, at date: Date) -> some View {
        HStack(spacing: 10) {
            Text("🎯")
                .font(AppTypography.text(.headline))

            Text("Focus")
                .font(AppTypography.text(.caption, weight: .semibold))
                .foregroundStyle(.secondary)

            Text(formattedClock(timer.elapsedSeconds(at: date)))
                .font(AppTypography.number(.headline))
                .lineLimit(1)

            Text(title(for: timer))
                .font(AppTypography.text(.subheadline))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            Button {
                let action: SharedFocusSessionAction = timer.focusState == .paused ? .resume : .pause
                SharedFocusCoordinator.transition(timer, action: action, in: modelContext)
            } label: {
                Label(
                    pauseButtonTitle(for: timer),
                    systemImage: timer.focusState == .paused ? "play.fill" : "pause.fill"
                )
                .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(pauseButtonTitle(for: timer))
            .help(pauseButtonTitle(for: timer))

            Button {
                SharedFocusCoordinator.transition(timer, action: .finish, in: modelContext)
                isMinimized = false
                onFinish()
            } label: {
                Label("Finish Focus Timer", systemImage: "checkmark")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Finish Focus Timer")
            .help("Finish Focus Timer")

            Button {
                isMinimized = false
                onExpand()
            } label: {
                Label("Expand Focus Timer", systemImage: "chevron.up")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Expand Focus Timer")
            .help("Expand Focus Timer")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: 760)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.secondary.opacity(0.16))
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func title(for timer: PersistedActiveTimer) -> String {
        if let title = nonEmptyString(timer.title) {
            return CategoryNameFormatting.title(title, categoryName: timer.categoryName)
        }

        if let categoryName = nonEmptyString(timer.categoryName) {
            return CategoryNameFormatting.displayName(categoryName)
        }

        return "Focus Timer"
    }

    private func completeCountdownIfNeeded(for timer: PersistedActiveTimer, at date: Date) {
        guard timer.focusMode == .countdown,
              timer.focusState == .running,
              let remainingSeconds = timer.remainingSeconds(at: date),
              remainingSeconds <= 0
        else {
            return
        }

        SharedFocusCoordinator.transition(
            timer,
            action: .finish,
            at: date.addingTimeInterval(remainingSeconds),
            in: modelContext
        )
        isMinimized = false
        onFinish()
    }

    private func pauseButtonTitle(for timer: PersistedActiveTimer) -> String {
        timer.focusState == .paused ? "Resume Focus Timer" : "Pause Focus Timer"
    }

    private func formattedClock(_ seconds: TimeInterval) -> String {
        let elapsedSeconds = max(0, Int(seconds.rounded(.down)))
        let hours = elapsedSeconds / 3600
        let minutes = (elapsedSeconds % 3600) / 60
        let seconds = elapsedSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func nonEmptyString(_ value: String?) -> String? {
        guard let value,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }

        return value
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save focus timer changes: \(error)")
        }
    }
}
