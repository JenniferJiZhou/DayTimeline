import SwiftUI

struct TimelineRootView: View {
    let store: CalendarStore
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var viewMode: CalendarViewMode = .day
    @State private var anchorDate: Date = .now
    @State private var customSelectionMode: CustomSelectionMode = .dates
    @State private var selectedCustomDates: Set<Date> = []
    @State private var selectedCustomWeekStarts: Set<Date> = []
    @State private var isShowingCustomSelectionSheet = false
    @State private var isShowingQuickCalendar = false
    @State private var usesInlineQuickCalendar = false

    private let onCreateEntry: (TimelineAddRequest) -> Void
    private let onSelectItem: (SelectedTimelineItem) -> Void
    private let quickCalendarInlineThreshold: CGFloat = 840
    private let pinchInSwitchThreshold: CGFloat = 0.82

    init(
        store: CalendarStore,
        onCreateEntry: @escaping (TimelineAddRequest) -> Void = { _ in },
        onSelectItem: @escaping (SelectedTimelineItem) -> Void = { _ in }
    ) {
        self.store = store
        self.onCreateEntry = onCreateEntry
        self.onSelectItem = onSelectItem
    }

    var body: some View {
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        GeometryReader { geometry in
            VStack(spacing: 0) {
                if viewMode.showsStandaloneModePicker {
                    rootHeader

                    Divider()
                }

                HStack(spacing: 0) {
                    selectedView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .simultaneousGesture(zoomOutCalendarGesture)

                    if showsInlineQuickCalendar {
                        Divider()

                        quickCalendarPanel(presentation: .inline)
                            .frame(width: quickCalendarPanelWidth(for: geometry.size.width))
                    }
                }
            }
            .sheet(
                isPresented: quickCalendarSheetBinding
            ) {
                quickCalendarPanel(presentation: .sheet)
                    .calendarControlTint()
            }
            .onAppear {
                updateQuickCalendarPresentation(for: geometry.size.width)
            }
            .onChange(of: geometry.size.width) { _, newWidth in
                updateQuickCalendarPresentation(for: newWidth)
            }
        }
        .calendarCanvasBackground()
        .calendarControlTint(onCalendarSurface: true)
        .navigationTitle(compactNavigationTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(usesCompactHeaderLayout ? .inline : .automatic)
        #endif
        .sheet(isPresented: $isShowingCustomSelectionSheet) {
            CustomSelectionView(
                selectionMode: $customSelectionMode,
                selectedDates: $selectedCustomDates,
                selectedWeekStarts: $selectedCustomWeekStarts
            )
        }
        .onChange(of: viewMode) { _, newMode in
            if newMode != .day && newMode != .week {
                isShowingQuickCalendar = false
            }
        }
    }

    private var supportsQuickCalendar: Bool {
        viewMode == .day || viewMode == .week
    }

    @ViewBuilder
    private var rootHeader: some View {
        viewModePickerRow
            .padding(.horizontal)
            .padding(.vertical, rootHeaderVerticalPadding)
    }

    private var viewModePickerRow: some View {
        HStack(spacing: 8) {
            Picker("View Mode", selection: $viewMode) {
                ForEach(CalendarViewMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()

            Spacer()
        }
    }

    private var compactNavigationTitle: String {
        ""
    }

    private var usesCompactHeaderLayout: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var rootHeaderVerticalPadding: CGFloat {
        usesCompactHeaderLayout ? 6 : 10
    }

    private var zoomOutCalendarGesture: some Gesture {
        MagnificationGesture()
            .onEnded { scale in
                guard !isBlockingCalendarZoom else { return }
                guard scale < pinchInSwitchThreshold else { return }
                guard let nextMode = viewMode.broaderCalendarMode else { return }

                withAnimation(.easeInOut(duration: 0.18)) {
                    viewMode = nextMode
                }
            }
    }

    private var isBlockingCalendarZoom: Bool {
        isShowingCustomSelectionSheet
            || (isShowingQuickCalendar && !usesInlineQuickCalendar)
    }

    private var showsInlineQuickCalendar: Bool {
        isShowingQuickCalendar && supportsQuickCalendar && usesInlineQuickCalendar
    }

    private func quickCalendarPanelWidth(for availableWidth: CGFloat) -> CGFloat {
        min(max(availableWidth * 0.30, 280), 420)
    }

    private var quickCalendarSheetBinding: Binding<Bool> {
        Binding(
            get: {
                isShowingQuickCalendar
                    && supportsQuickCalendar
                    && !usesInlineQuickCalendar
            },
            set: { isPresented in
                if !isPresented {
                    isShowingQuickCalendar = false
                }
            }
        )
    }

    private func updateQuickCalendarPresentation(for availableWidth: CGFloat) {
        usesInlineQuickCalendar = availableWidth >= quickCalendarInlineThreshold
    }

    private func quickCalendarPanel(
        presentation: QuickCalendarPanelPresentation
    ) -> some View {
        QuickCalendarPanelView(
            store: store,
            initialSelectedDate: anchorDate,
            presentation: presentation,
            onClose: {
                isShowingQuickCalendar = false
            },
            onGoToDay: { date in
                anchorDate = date
                viewMode = .day
                isShowingQuickCalendar = false
            }
        )
    }

    @ViewBuilder
    private var selectedView: some View {
        switch viewMode {
        case .day:
            DayTimelineView(
                store: store,
                displayedDate: $anchorDate,
                viewMode: $viewMode,
                onCreateEntry: onCreateEntry,
                onSelectItem: onSelectItem,
                onShowQuickCalendar: {
                    isShowingQuickCalendar = true
                }
            )
        case .week:
            WeekTimelineView(
                store: store,
                anchorDate: $anchorDate,
                viewMode: $viewMode,
                onCreateEntry: onCreateEntry,
                onSelectItem: onSelectItem,
                onSelectDate: { date in
                    anchorDate = date
                    viewMode = .day
                },
                onShowQuickCalendar: {
                    isShowingQuickCalendar = true
                }
            )
        case .month:
            MonthCalendarView(
                store: store,
                anchorDate: $anchorDate,
                onSelectDate: { date in
                    anchorDate = date
                    viewMode = .day
                },
                onEditItem: onSelectItem,
                onCreateEntry: onCreateEntry
            )
        case .year:
            YearCalendarView(
                anchorDate: $anchorDate,
                onSelectDay: { date in
                    anchorDate = date
                    viewMode = .day
                },
                onSelectMonth: { monthStart in
                    anchorDate = monthStart
                    viewMode = .month
                }
            )
        case .custom:
            CustomTimelinePlaceholderView(
                store: store,
                selectionMode: customSelectionMode,
                selectedDates: selectedCustomDates,
                selectedWeekStarts: selectedCustomWeekStarts,
                onEditDates: {
                    isShowingCustomSelectionSheet = true
                },
                onSelectItem: onSelectItem,
                onCreateEntry: onCreateEntry
            )
        }
    }
}
