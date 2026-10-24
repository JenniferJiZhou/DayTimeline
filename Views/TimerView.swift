import SwiftData
import SwiftUI

struct TimerView: View {
    let store: CalendarStore
    @Binding var isFocusTimerMinimized: Bool

    @Environment(\.modelContext) private var modelContext
    @Query private var persistedTimers: [PersistedActiveTimer]
    @Query(sort: \PersistedFocusItem.sortOrder)
    private var focusItems: [PersistedFocusItem]
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var personalTaskItems: [PersistedPersonalTaskItem]

    @State private var isShowingSetup = false
    @State private var isShowingAddFocusOptions = false
    @State private var focusItemSheet: FocusItemSheet?
    @State private var selectedFocusItem: FocusItemSelection?
    @State private var selectedTimerMode: ActiveTimerMode = .focus

    var body: some View {
        #if os(macOS)
        baseContent
        #else
        baseContent
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var baseContent: some View {
        ZStack {
            Color.secondary.opacity(0.05)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 28) {
                    timerModePicker

                    TimerStartButton(diameter: 160) {
                        isShowingSetup = true
                    }

                    if selectedTimerMode == .focus {
                        focusItemsToolbar
                        focusItemsContent
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("")
        .sheet(isPresented: $isShowingSetup) {
            NavigationStack {
                TimerSetupView(
                    store: store,
                    defaultCategory: defaultFocusCategory,
                    activeTimerMode: selectedTimerMode,
                    onStart: { mode, title, category, linkedItemSelection, duration in
                        startTimer(
                            activeTimerMode: selectedTimerMode,
                            mode: mode,
                            title: title,
                            countdownDurationSeconds: duration,
                            category: category,
                            linkedItemSelection: linkedItemSelection
                        )
                    },
                    onCancel: {
                        isShowingSetup = false
                    }
                )
            }
        }
        .confirmationDialog(
            "Add Focus Item",
            isPresented: $isShowingAddFocusOptions,
            titleVisibility: .visible
        ) {
            Button("Create Focus Item") {
                focusItemSheet = .create
            }

            Button("Choose from Life Category") {
                focusItemSheet = .chooseLifeCategory
            }

            Button("Choose from Task") {
                focusItemSheet = .chooseTask
            }

            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $focusItemSheet) { sheet in
            NavigationStack {
                focusItemSheetContent(for: sheet)
            }
        }
        .sheet(item: $selectedFocusItem) { selection in
            NavigationStack {
                if let item = focusItems.first(where: { $0.idValue == selection.id }) {
                    FocusItemDetailView(
                        store: store,
                        item: item,
                        linkedDisplayMetadata: linkedDisplayMetadata(for: item),
                        onStart: {
                            startTimer(from: item)
                            selectedFocusItem = nil
                        }
                    )
                } else {
                    ContentUnavailableView(
                        "Focus Item Not Found",
                        systemImage: "timer",
                        description: Text("This focus item may have already been removed.")
                    )
                }
            }
        }
        .onAppear {
            cleanUpExtraTimers()
        }
        .onChange(of: persistedTimers.map(\.idValue)) { _, _ in
            cleanUpExtraTimers()
        }
    }

    @ViewBuilder
    private var focusItemsContent: some View {
        let visibleItems = focusItems
            .filter(isFocusItemVisible)
            .sorted {
                if $0.sortOrder == $1.sortOrder {
                    return $0.title < $1.title
                }

                return $0.sortOrder < $1.sortOrder
            }

        if !visibleItems.isEmpty {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 260), spacing: 12)],
                spacing: 12
            ) {
                ForEach(visibleItems, id: \.idValue) { item in
                    FocusItemCardView(
                        item: item,
                        linkedDisplayMetadata: linkedDisplayMetadata(for: item),
                        onStart: {
                            startTimer(from: item)
                        },
                        onOpenDetail: {
                            selectedFocusItem = FocusItemSelection(id: item.idValue)
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func focusItemSheetContent(for sheet: FocusItemSheet) -> some View {
        switch sheet {
        case .create:
            FocusItemCreateView(
                store: store,
                defaultCategory: defaultFocusCategory,
                onCancel: {
                    focusItemSheet = nil
                },
                onSave: {
                    focusItemSheet = nil
                }
            )
        case .chooseLifeCategory:
            FocusLifeCategoryChooserView(
                store: store,
                fallbackCategories: store.categories,
                onFinish: {
                    focusItemSheet = nil
                }
            )
        case .chooseTask:
            FocusItemConfigureFromTaskFlowView(
                store: store,
                defaultCategory: defaultFocusCategory,
                onCancel: {
                    focusItemSheet = nil
                },
                onSave: {
                    focusItemSheet = nil
                }
            )
        }
    }

    private var focusItemsToolbar: some View {
        HStack {
            Spacer()

            Button {
                isShowingAddFocusOptions = true
            } label: {
                Image(systemName: "plus")
                    .font(.title3.weight(.semibold))
                    .frame(width: 42, height: 42)
                    .background(
                        Circle()
                            .fill(Color.secondary.opacity(0.12))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add focus item")
        }
        .frame(maxWidth: 620)
    }

    private var timerModePicker: some View {
        Picker("Timer Mode", selection: $selectedTimerMode) {
            ForEach(ActiveTimerMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 360)
    }

    private var defaultFocusCategory: LifeCategory? {
        store.categories.first { $0.name == "Other" }
            ?? store.categories.sorted { $0.sortOrder < $1.sortOrder }.first
    }

    private var activeTimer: PersistedActiveTimer? {
        PersistedActiveTimer.activeTimer(in: persistedTimers)
    }

    private func startTimer(
        activeTimerMode: ActiveTimerMode = .regular,
        mode: FocusTimerMode,
        title: String,
        countdownDurationSeconds: TimeInterval?,
        category: LifeCategory? = nil,
        linkedItemSelection: LinkedTimeBlockItemSelection? = nil
    ) {
        if activeTimerMode == .focus {
            isFocusTimerMinimized = false
        }

        for timer in persistedTimers {
            modelContext.delete(timer)
        }

        let now = Date()
        let timer = PersistedActiveTimer(
                modeRawValue: mode.rawValue,
                activeTimerMode: activeTimerMode,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                categoryName: category?.name,
                categorySymbolName: category?.symbolName,
                categoryColorName: category?.colorName,
                countdownDurationSeconds: mode == .countdown ? countdownDurationSeconds : nil,
                startedAt: now,
                pausedAt: nil,
                completedAt: nil,
                accumulatedPausedSeconds: 0,
                currentActiveSegmentStartedAt: now,
                stateRawValue: FocusTimerState.running.rawValue,
                createdAt: now,
                updatedAt: now,
                linkedTaskKindRaw: linkedItemSelection?.kind.rawValue,
                linkedTaskId: linkedItemSelection?.id,
                linkedTaskTitleSnapshot: linkedItemSelection?.title,
                linkedTaskCategoryNameSnapshot: linkedItemSelection?.categoryName,
                linkedTaskDateSnapshot: linkedItemSelection?.date,
                linkedDeadlineOccurrenceDueDate: linkedItemSelection?.deadlineOccurrenceDueDate
            )
        modelContext.insert(timer)
        if activeTimerMode == .focus {
            SharedFocusCoordinator.publishStart(timer, in: modelContext)
        } else {
            saveModelChanges()
        }
        isShowingSetup = false
    }

    private func startTimer(from item: PersistedFocusItem) {
        guard activeTimer == nil else {
            return
        }

        startTimer(
            activeTimerMode: .focus,
            mode: item.focusMode,
            title: item.title,
            countdownDurationSeconds: item.focusMode == .countdown
                ? item.countdownDurationSeconds
                : nil,
            category: item.lifeCategorySnapshot,
            linkedItemSelection: item.linkedItemSelection
        )
    }

    private func isFocusItemVisible(_ item: PersistedFocusItem) -> Bool {
        guard !item.isArchived else {
            return false
        }

        guard let linkedSelection = item.linkedItemSelection else {
            return true
        }

        switch linkedSelection.kind {
        case .due:
            return isLinkedDueActive(linkedSelection)

        case .project, .flower, .growth:
            guard let linkedKind = personalTaskKind(for: linkedSelection.kind) else {
                return false
            }

            return personalTaskItems.contains { task in
                task.idValue == linkedSelection.id
                    && task.kindRawValue == linkedKind.rawValue
                    && !task.isArchived
                    && !task.isCompleted
            }
        }
    }

    private func linkedDisplayMetadata(for item: PersistedFocusItem) -> LinkedTaskDisplayMetadata? {
        guard let selection = item.linkedItemSelection else {
            return nil
        }

        return LinkedTaskDisplayResolver.metadata(
            for: selection,
            personalTaskItems: personalTaskItems,
            lifeCategories: store.categories,
            fallbackCategory: item.lifeCategorySnapshot
        )
    }

    private func isLinkedDueActive(_ linkedSelection: LinkedTimeBlockItemSelection) -> Bool {
        guard let deadlineId = UUID(uuidString: linkedSelection.id),
              let deadline = store.deadline(id: deadlineId)
        else {
            return false
        }

        guard deadline.repeatRule.isRepeating else {
            return !deadline.isCompleted
        }

        guard let occurrenceDueDate = linkedSelection.deadlineOccurrenceDueDate,
              let occurrenceDay = Calendar.current.dateInterval(of: .day, for: occurrenceDueDate)
        else {
            return !deadline.isCompleted
        }

        return DeadlineRecurrence
            .occurrences(for: deadline, in: occurrenceDay)
            .contains { occurrence in
                occurrence.deadline.id == deadlineId
                    && occurrence.occurrenceDueDate.timeIntervalSinceReferenceDate == occurrenceDueDate.timeIntervalSinceReferenceDate
                    && !occurrence.isCompleted
            }
    }

    private func personalTaskKind(for linkedKind: LinkedTimeBlockItemKind) -> PersonalTaskKind? {
        switch linkedKind {
        case .due:
            return nil
        case .project:
            return .project
        case .flower:
            return .flower
        case .growth:
            return .growth
        }
    }

    private func cleanUpExtraTimers() {
        let activeTimers = persistedTimers
            .filter { $0.focusState != .idle }
            .sorted { $0.updatedAt > $1.updatedAt }

        guard activeTimers.count > 1 else {
            return
        }

        for timer in activeTimers.dropFirst() {
            modelContext.delete(timer)
        }
        saveModelChanges()
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save active timer: \(error)")
        }
    }
}

private enum FocusItemSheet: Identifiable {
    case create
    case chooseLifeCategory
    case chooseTask

    var id: String {
        switch self {
        case .create:
            "create"
        case .chooseLifeCategory:
            "choose-life-category"
        case .chooseTask:
            "choose-task"
        }
    }
}

private struct FocusItemSelection: Identifiable {
    var id: String
}

private struct FocusItemDetailView: View {
    let store: CalendarStore
    @Bindable var item: PersistedFocusItem
    var linkedDisplayMetadata: LinkedTaskDisplayMetadata?
    var onStart: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var isShowingEdit = false
    @State private var isShowingDeleteConfirmation = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    Divider()
                    metadataSection
                    focusHistorySection
                }
                .padding(.horizontal, 24)
                .padding(.top, 40)
                .padding(.bottom, 18)
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity)
            }

            Divider()

            actionBar
        }
        .navigationTitle("")
        .overlay(alignment: .topTrailing) {
            closeButton
                .padding(.top, 12)
                .padding(.trailing, 18)
        }
        .sheet(isPresented: $isShowingEdit) {
            NavigationStack {
                FocusItemCreateView(
                    store: store,
                    defaultCategory: item.lifeCategorySnapshot,
                    editingItem: item,
                    shouldFocusTitleOnAppear: false,
                    onCancel: {
                        isShowingEdit = false
                    },
                    onSave: {
                        isShowingEdit = false
                    }
                )
            }
        }
        .confirmationDialog(
            "Delete Focus Item?",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteFocusItem()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the focus template only. Past timeline sessions will stay.")
        }
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel("Close")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: primarySymbolName)
                .font(.title3.weight(.bold))
                .foregroundStyle(primaryColor)
                .frame(width: 36, height: 36)
                .background(
                    Circle()
                        .fill(primaryColor.opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 5) {
                Text(CategoryNameFormatting.title(item.title, categoryName: item.categoryName))
                    .font(AppTypography.text(.title2, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)

                Text(CategoryNameFormatting.displayName(item.categoryName))
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button("Start") {
                onStart()
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
    }

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            metadataRow(
                icon: "timer",
                title: item.focusMode.title,
                subtitle: modeSubtitle
            )

            if let selection = item.linkedItemSelection {
                metadataRow(
                    icon: linkedDisplayMetadata?.symbolName ?? symbolName(for: selection.kind),
                    tintColor: linkedDisplayMetadata?.tintColor,
                    title: selection.title,
                    subtitle: linkedSubtitle(for: selection)
                )
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var focusHistorySection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Focus history")
                .font(AppTypography.text(.subheadline, weight: .semibold))

            if let history = focusHistory {
                Text("\(history.sessionCount) \(history.sessionCount == 1 ? "session" : "sessions") · \(DateFormatting.formatDurationShort(history.totalDuration)) total")
                    .font(AppTypography.text(.subheadline, weight: .semibold))

                Text("Last focused \(formattedHistoryDate(history.lastFocused))")
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
            } else {
                Text(item.linkedItemSelection == nil ? "No linked focus history yet" : "No focus sessions yet")
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
    }

    private func metadataRow(
        icon: String,
        tintColor: Color? = nil,
        title: String,
        subtitle: String?
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(tintColor ?? .secondary)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppTypography.text(.subheadline, weight: .semibold))
                    .lineLimit(1)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button("Delete", role: .destructive) {
                isShowingDeleteConfirmation = true
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .tint(.red)

            Spacer(minLength: 12)

            Button("Edit") {
                isShowingEdit = true
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)

            Button("Retire") {
                retireFocusItem()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var modeSubtitle: String? {
        guard item.focusMode == .countdown else {
            return nil
        }

        return DateFormatting.formatDurationShort(item.countdownDurationSeconds ?? 0)
    }

    private var focusHistory: FocusItemHistory? {
        guard let linkedSelection = item.linkedItemSelection else {
            return nil
        }

        let sessions = store.actualSessions(
            linkedTaskKind: linkedSelection.kind.rawValue,
            linkedTaskId: linkedSelection.id
        )

        guard !sessions.isEmpty else {
            return nil
        }

        let totalDuration = sessions.reduce(0) { total, session in
            total + max(0, session.endTime.timeIntervalSince(session.startTime))
        }
        let lastFocused = sessions.map(\.endTime).max() ?? Date()

        return FocusItemHistory(
            sessionCount: sessions.count,
            totalDuration: totalDuration,
            lastFocused: lastFocused
        )
    }

    private var categoryColor: Color {
        CategoryColor.color(for: item.categoryColorName)
    }

    private var primarySymbolName: String {
        (linkedDisplayMetadata?.isProject == true ? linkedDisplayMetadata?.projectPrimarySymbolName : nil)
            ?? item.categorySymbolName
    }

    private var primaryColor: Color {
        (linkedDisplayMetadata?.isProject == true ? linkedDisplayMetadata?.projectPrimaryTintColor : nil)
            ?? categoryColor
    }

    private func linkedSubtitle(for selection: LinkedTimeBlockItemSelection) -> String {
        var parts = [selection.kind.linkDisplayLabel]

        if let categoryName = selection.categoryName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !categoryName.isEmpty {
            parts.append(CategoryNameFormatting.displayName(categoryName))
        }

        if let date = selection.deadlineOccurrenceDueDate ?? selection.date {
            parts.append(compactDate(date))
        }

        return parts.joined(separator: " · ")
    }

    private func symbolName(for kind: LinkedTimeBlockItemKind) -> String {
        switch kind {
        case .due:
            return "checkmark.circle"
        case .project:
            return "folder"
        case .flower:
            return "camera.macro"
        case .growth:
            return "leaf"
        }
    }

    private func compactDate(_ date: Date) -> String {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let currentYear = calendar.component(.year, from: Date())
        let year = components.year ?? currentYear
        let month = components.month ?? 1
        let day = components.day ?? 1

        if year == currentYear {
            return "\(month)/\(day)"
        }

        return "\(year)/\(month)/\(day)"
    }

    private func formattedHistoryDate(_ date: Date) -> String {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        let dateYear = calendar.component(.year, from: date)

        if currentYear == dateYear {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }

        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private func retireFocusItem() {
        item.isArchived = true
        item.updatedAt = Date()
        saveModelChanges()
        dismiss()
    }

    private func deleteFocusItem() {
        modelContext.delete(item)
        saveModelChanges()
        dismiss()
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save focus item changes: \(error)")
        }
    }
}

private struct FocusItemHistory {
    var sessionCount: Int
    var totalDuration: TimeInterval
    var lastFocused: Date
}

private struct FocusItemConfigureFromTaskFlowView: View {
    let store: CalendarStore
    var defaultCategory: LifeCategory?
    var onCancel: () -> Void
    var onSave: () -> Void

    @State private var selectedTask: LinkedTimeBlockItemSelection?

    var body: some View {
        if let selectedTask {
            FocusItemCreateView(
                store: store,
                defaultCategory: selectedTask.suggestedLifeCategory(in: store.categories)
                    ?? defaultCategory,
                initialTitle: selectedTask.title,
                initialLinkedItemSelection: selectedTask,
                shouldFocusTitleOnAppear: false,
                onCancel: onCancel,
                onSave: onSave
            )
        } else {
            LinkTaskProjectChooserView(
                store: store,
                title: "Choose from Task",
                dismissesAfterSelection: false
            ) { selection in
                selectedTask = selection
            }
        }
    }
}
