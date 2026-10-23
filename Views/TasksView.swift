import SwiftUI

enum TasksSurfaceMode: String {
    case doList
    case matrix
    case habits
}

struct TasksView: View {
    let store: CalendarStore
    let matrixStore: MatrixStore
    @AppStorage("dayTimeline.tasks.surfaceMode")
    private var surfaceModeRawValue = TasksSurfaceMode.doList.rawValue

    private var surfaceMode: TasksSurfaceMode {
        get { TasksSurfaceMode(rawValue: surfaceModeRawValue) ?? .doList }
        nonmutating set { surfaceModeRawValue = newValue.rawValue }
    }

    var body: some View {
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        VStack(spacing: 0) {
            Picker("Tasks surface", selection: Binding(
                get: { surfaceMode },
                set: { surfaceMode = $0 }
            )) {
                Text("DO").tag(TasksSurfaceMode.doList)
                Text("Matrix").tag(TasksSurfaceMode.matrix)
                Text("Tracker").tag(TasksSurfaceMode.habits)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)

            switch surfaceMode {
            case .doList:
                DoTasksView(store: store)
            case .matrix:
                MatrixView(
                    calendarStore: store,
                    matrixStore: matrixStore,
                    onFirstRunCancel: { surfaceMode = .doList }
                )
            case .habits:
                HabitsView(timeContext: store.timeContext)
            }
        }
    }
}

private struct DoTasksView: View {
    let store: CalendarStore

    var body: some View {
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if geometry.size.width >= 900 {
                        HStack(alignment: .top, spacing: 18) {
                            DueBoardView(store: store)
                                .frame(maxWidth: .infinity, alignment: .topLeading)

                            personalSections
                                .frame(width: min(max(geometry.size.width * 0.32, 300), 420), alignment: .top)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 18) {
                            DueBoardView(store: store)
                            personalSections
                        }
                    }

                    TinyTaskStripView(store: store)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: 1280, alignment: .topLeading)
                .frame(maxWidth: .infinity)
            }
            .background(Color.secondary.opacity(0.05).ignoresSafeArea())
        }
        .navigationTitle("")
    }

    private var personalSections: some View {
        VStack(spacing: 14) {
            ForEach(PersonalTaskKind.allCases) { kind in
                PersonalTaskSectionView(
                    kind: kind,
                    fallbackCategories: store.categories
                )
            }
        }
    }
}

private struct TinyTaskStripView: View {
    let store: CalendarStore
    @State private var isShowingNewTiny = false
    @State private var editingTinyTask: TinyTaskEditTarget?
    @State private var duplicatingTinyTask: TinyTaskEditTarget?
    @State private var pendingHideTinyIDs: Set<UUID> = []
    @State private var pendingHideTokens: [UUID: UUID] = [:]

    private var defaultNewTinyDate: Date {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        return calendar.startOfDay(for: tomorrow)
    }

    private var visibleTasks: [PersistedTinyTaskItem] {
        TinyTaskPresentation.visibleTasks(
            from: store.tinyTasks.filter { !$0.isArchived },
            pendingHideIDs: pendingHideTinyIDs
        )
    }

    var body: some View {
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        HStack(spacing: 9) {
            Button {
                isShowingNewTiny = true
            } label: {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .frame(width: 24, height: 24)
                    .background(
                        Circle()
                            .fill(Color.accentColor.opacity(0.14))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New memo")

            Text("Memos")
                .font(AppTypography.text(.callout, weight: .semibold))
                .lineLimit(1)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if visibleTasks.isEmpty {
                        Text("No memos")
                            .font(AppTypography.text(.caption))
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(visibleTasks, id: \.id) { task in
                            TinyTaskChipView(
                                task: task,
                                onToggle: {
                                    toggleTinyTask(task)
                                },
                                onEdit: {
                                    editingTinyTask = TinyTaskEditTarget(task: task)
                                },
                                onDelete: {
                                    clearPendingHide(for: task.id)
                                    store.deleteTinyTask(id: task.id)
                                }
                            )
                        }
                    }
                }
                .padding(.vertical, 1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.background.opacity(0.82))
                .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
        )
        .sheet(isPresented: $isShowingNewTiny) {
            NavigationStack {
                TinyTaskEditSheet(
                    title: "New Memo",
                    initialTitle: "",
                    initialTargetDate: defaultNewTinyDate,
                    initialRangeStartDate: nil,
                    initialRangeStartTime: nil,
                    initialTargetTime: nil,
                    initialRemindAt: nil,
                    initialIsHighImportance: false,
                    onCancel: {
                        isShowingNewTiny = false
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
                        isShowingNewTiny = false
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
}

private struct TinyTaskChipView: View {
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
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(urgency.controlColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isCompleted ? "Mark memo incomplete" : "Mark memo complete")

            Button {
                onEdit()
            } label: {
                Text(displayTitle)
                    .font(AppTypography.text(.subheadline))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .strikethrough(isCompleted, color: .secondary)
                    .foregroundStyle(urgency.textColor)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(Color.secondary.opacity(isCompleted ? 0.07 : 0.10))
        )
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

struct HighImportanceMemoChipView: View {
    let memo: PersistedTinyTaskItem
    var isCompact: Bool = false
    var fillsAvailableWidth: Bool = true
    var foregroundColor: Color? = nil
    var onToggle: () -> Void
    var onEdit: () -> Void
    var onDelete: (() -> Void)? = nil

    private var tint: Color {
        .orange
    }

    var body: some View {
        HStack(spacing: isCompact ? 4 : 5) {
            Button(action: onToggle) {
                Image(systemName: memo.completedAt == nil ? "circle" : "checkmark.circle.fill")
                    .font(isCompact
                        ? AppTypography.text(.caption2, weight: .semibold)
                        : AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: isCompact ? 12 : 14, height: isCompact ? 12 : 14)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(memo.completedAt == nil ? "Mark memo complete" : "Mark memo incomplete")

            Button(action: onEdit) {
                Text(TinyTaskPresentation.displayTitle(for: memo))
                    .font(isCompact
                        ? AppTypography.text(.caption2, weight: .medium)
                        : AppTypography.text(.caption, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(foregroundColor ?? .primary)
                    .frame(maxWidth: fillsAvailableWidth ? .infinity : nil, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, isCompact ? 5 : 7)
        .padding(.vertical, isCompact ? 3 : 4)
        .background(
            RoundedRectangle(cornerRadius: isCompact ? 7 : 9, style: .continuous)
                .fill(tint.opacity(0.12))
        )
        .overlay {
            RoundedRectangle(cornerRadius: isCompact ? 7 : 9, style: .continuous)
                .stroke(tint.opacity(0.32), lineWidth: 1)
        }
        .contextMenu {
            if let onDelete {
                Button("Delete", role: .destructive, action: onDelete)
            }
        }
    }
}

struct TinyTaskEditTarget: Identifiable {
    let id: UUID
    var title: String
    var targetDate: Date?
    var rangeStartDate: Date?
    var rangeStartTime: Date?
    var targetTime: Date?
    var remindAt: Date?
    var isHighImportance: Bool

    init(task: PersistedTinyTaskItem) {
        id = task.id
        title = task.title
        targetDate = task.targetDate
        rangeStartDate = task.rangeStartDate
        rangeStartTime = task.rangeStartTime
        targetTime = task.targetTime
        remindAt = task.remindAt
        isHighImportance = task.isHighImportance
    }

    init(
        id: UUID = UUID(),
        title: String,
        targetDate: Date?,
        rangeStartDate: Date?,
        rangeStartTime: Date?,
        targetTime: Date?,
        remindAt: Date?,
        isHighImportance: Bool
    ) {
        self.id = id
        self.title = title
        self.targetDate = targetDate
        self.rangeStartDate = rangeStartDate
        self.rangeStartTime = rangeStartTime
        self.targetTime = targetTime
        self.remindAt = remindAt
        self.isHighImportance = isHighImportance
    }
}

struct TinyTaskDuplicateSheet: View {
    let store: CalendarStore
    let draft: TinyTaskEditTarget
    var onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            TinyTaskEditSheet(
                title: "New Memo",
                initialTitle: draft.title,
                initialTargetDate: draft.targetDate,
                initialRangeStartDate: draft.rangeStartDate,
                initialRangeStartTime: draft.rangeStartTime,
                initialTargetTime: draft.targetTime,
                initialRemindAt: draft.remindAt,
                initialIsHighImportance: draft.isHighImportance,
                onCancel: onDismiss,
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
                    onDismiss()
                }
            )
        }
    }
}

enum TinyTaskUrgency {
    case overdue
    case today
    case future
    case none
    case completed

    var textColor: Color {
        switch self {
        case .overdue:
            return .red
        case .today:
            return .orange
        case .future:
            return .primary
        case .none:
            return .primary
        case .completed:
            return .secondary
        }
    }

    var controlColor: Color {
        switch self {
        case .overdue:
            return .red
        case .today:
            return .orange
        case .future:
            return .accentColor
        case .none:
            return .accentColor
        case .completed:
            return .secondary
        }
    }
}

enum TinyTaskPresentation {
    static let completedHideDelay: TimeInterval = 3

    static func visibleTasks(
        from tasks: [PersistedTinyTaskItem],
        pendingHideIDs: Set<UUID>,
        calendar: Calendar = .current
    ) -> [PersistedTinyTaskItem] {
        tasks
            .filter { task in
                task.completedAt == nil || pendingHideIDs.contains(task.id)
            }
            .sorted {
                tinyTaskSort($0, $1, calendar: calendar)
            }
    }

    static func dailyVisibleTasks(
        from tasks: [PersistedTinyTaskItem],
        for displayedDay: Date,
        pendingHideIDs: Set<UUID>,
        calendar: Calendar = .current,
        allowNoDateOnPastDays: Bool = true
    ) -> [PersistedTinyTaskItem] {
        let day = calendar.startOfDay(for: displayedDay)
        let today = calendar.startOfDay(for: Date())
        let eligibleTasks = tasks
            .filter { task in
                !task.isArchived
                    && !task.isHighImportance
                    && (task.completedAt == nil || pendingHideIDs.contains(task.id))
                    && shouldIncludeNoDateMemo(
                        task,
                        displayedDay: day,
                        today: today,
                        allowNoDateOnPastDays: allowNoDateOnPastDays
                    )
                    && isVisible(task, on: day, calendar: calendar)
            }

        return eligibleTasks.sorted {
            dailyTinyTaskSort($0, $1, displayedDay: day, calendar: calendar)
        }
    }

    static func highImportanceTasks(
        from tasks: [PersistedTinyTaskItem],
        for displayedDay: Date,
        calendar: Calendar = .current,
        allowNoDateOnPastDays: Bool = true
    ) -> [PersistedTinyTaskItem] {
        let day = calendar.startOfDay(for: displayedDay)
        let today = calendar.startOfDay(for: Date())
        return tasks
            .filter { task in
                !task.isArchived
                    && task.isHighImportance
                    && task.completedAt == nil
                    && shouldIncludeNoDateMemo(
                        task,
                        displayedDay: day,
                        today: today,
                        allowNoDateOnPastDays: allowNoDateOnPastDays
                    )
                    && isVisible(task, on: day, calendar: calendar)
            }
            .sorted {
                dailyTinyTaskSort($0, $1, displayedDay: day, calendar: calendar)
            }
    }

    static func displayTitle(for task: PersistedTinyTaskItem) -> String {
        let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = dateRangeTitle(for: task) else {
            guard let targetTime = task.targetTime ?? task.remindAt else {
                return title
            }
            return "\(DateFormatting.clockTime24Hour(targetTime)) \(title)"
        }
        return "\(title)  ·  \(range)"
    }

    static func dateRangeTitle(
        for task: PersistedTinyTaskItem,
        calendar: Calendar = .current
    ) -> String? {
        let start = task.rangeStartDate.map { calendar.startOfDay(for: $0) }
        let end = task.targetDate.map { calendar.startOfDay(for: $0) }

        switch (start, end) {
        case let (start?, end?):
            if start == end {
                if let startTime = task.rangeStartTime,
                   let endTime = task.targetTime {
                    return "\(compactDate(start)) \(DateFormatting.clockTime24Hour(startTime)) → \(DateFormatting.clockTime24Hour(endTime))"
                }
                return compactDate(start)
            }
            return "\(endpointTitle(date: start, time: task.rangeStartTime)) → \(endpointTitle(date: end, time: task.targetTime))"
        case let (start?, nil):
            return "\(endpointTitle(date: start, time: task.rangeStartTime)) →"
        case let (nil, end?):
            let createdDay = calendar.startOfDay(for: task.createdAt)
            return "\(compactDate(createdDay)) → \(endpointTitle(date: end, time: task.targetTime))"
        case (nil, nil):
            return nil
        }
    }

    static func isVisible(
        _ task: PersistedTinyTaskItem,
        on displayedDay: Date,
        calendar: Calendar = .current
    ) -> Bool {
        let day = calendar.startOfDay(for: displayedDay)
        let explicitStart = task.rangeStartDate.map { calendar.startOfDay(for: $0) }
        let end = task.targetDate.map { calendar.startOfDay(for: $0) }

        switch (explicitStart, end) {
        case let (start?, end?):
            let lower = min(start, end)
            let upper = max(start, end)
            return day >= lower && day <= upper
        case let (start?, nil):
            return day >= start
        case let (nil, end?):
            let createdDay = calendar.startOfDay(for: task.createdAt)
            return (day >= createdDay && day <= end)
                || (task.completedAt == nil && day > end)
        case (nil, nil):
            return true
        }
    }

    static func urgency(
        for task: PersistedTinyTaskItem,
        calendar: Calendar = .current,
        currentDate: Date = Date()
    ) -> TinyTaskUrgency {
        guard task.completedAt == nil else {
            return .completed
        }

        let start = task.rangeStartDate.map { calendar.startOfDay(for: $0) }
        let end = task.targetDate.map { calendar.startOfDay(for: $0) }
        guard start != nil || end != nil else {
            return .none
        }

        let today = calendar.startOfDay(for: currentDate)
        if let end, end < today {
            return .overdue
        }

        if let start, today < start {
            return .future
        }

        if isVisible(task, on: today, calendar: calendar) {
            return .today
        }

        return .future
    }

    static func dateTitle(_ date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) {
            return "Today"
        }

        if calendar.isDateInTomorrow(date) {
            return "Tomorrow"
        }

        if calendar.isDateInYesterday(date) {
            return "Yesterday"
        }

        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    private static func tinyTaskSort(
        _ lhs: PersistedTinyTaskItem,
        _ rhs: PersistedTinyTaskItem,
        calendar: Calendar
    ) -> Bool {
        let lhsCompleted = lhs.completedAt != nil
        let rhsCompleted = rhs.completedAt != nil
        if lhsCompleted != rhsCompleted {
            return !lhsCompleted
        }

        if !lhsCompleted, !rhsCompleted {
            let lhsUrgency = urgencyRank(for: lhs, calendar: calendar)
            let rhsUrgency = urgencyRank(for: rhs, calendar: calendar)

            if lhsUrgency != rhsUrgency {
                return lhsUrgency < rhsUrgency
            }
        }

        switch (lhs.targetDate, rhs.targetDate) {
        case let (lhsDate?, rhsDate?):
            let lhsDay = calendar.startOfDay(for: lhsDate)
            let rhsDay = calendar.startOfDay(for: rhsDate)
            if lhsDay != rhsDay {
                return lhsDay < rhsDay
            }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }

        switch (lhs.targetTime, rhs.targetTime) {
        case let (lhsTime?, rhsTime?):
            if lhsTime != rhsTime {
                return lhsTime < rhsTime
            }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }

        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }

        return lhs.createdAt < rhs.createdAt
    }

    private static func dailyTinyTaskSort(
        _ lhs: PersistedTinyTaskItem,
        _ rhs: PersistedTinyTaskItem,
        displayedDay: Date,
        calendar: Calendar
    ) -> Bool {
        let lhsCompleted = lhs.completedAt != nil
        let rhsCompleted = rhs.completedAt != nil
        if lhsCompleted != rhsCompleted {
            return !lhsCompleted
        }

        let lhsGroup = dailyGroupRank(for: lhs, displayedDay: displayedDay, calendar: calendar)
        let rhsGroup = dailyGroupRank(for: rhs, displayedDay: displayedDay, calendar: calendar)
        if lhsGroup != rhsGroup {
            return lhsGroup < rhsGroup
        }

        switch lhsGroup {
        case 0:
            if let lhsDay = lhs.targetDate.map({ calendar.startOfDay(for: $0) }),
               let rhsDay = rhs.targetDate.map({ calendar.startOfDay(for: $0) }),
               lhsDay != rhsDay {
                return lhsDay > rhsDay
            }
        case 1, 3:
            switch (lhs.targetDate, rhs.targetDate) {
            case let (lhsDate?, rhsDate?):
                let lhsDay = calendar.startOfDay(for: lhsDate)
                let rhsDay = calendar.startOfDay(for: rhsDate)
                if lhsDay != rhsDay {
                    return lhsDay < rhsDay
                }
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                break
            }
        default:
            break
        }

        return tinyTaskTieBreak(lhs, rhs)
    }

    private static func dailyGroupRank(
        for task: PersistedTinyTaskItem,
        displayedDay: Date,
        calendar: Calendar
    ) -> Int {
        guard task.rangeStartDate != nil || task.targetDate != nil else {
            return 2
        }

        if let end = task.targetDate.map({ calendar.startOfDay(for: $0) }),
           end < displayedDay {
            return 0
        }

        return 1
    }

    private static func shouldIncludeNoDateMemo(
        _ task: PersistedTinyTaskItem,
        displayedDay: Date,
        today: Date,
        allowNoDateOnPastDays: Bool
    ) -> Bool {
        if task.targetDate == nil,
           task.rangeStartDate == nil,
           !allowNoDateOnPastDays,
           displayedDay < today {
            return false
        }

        return true
    }

    private static func tinyTaskTieBreak(
        _ lhs: PersistedTinyTaskItem,
        _ rhs: PersistedTinyTaskItem
    ) -> Bool {
        switch (lhs.targetTime, rhs.targetTime) {
        case let (lhsTime?, rhsTime?):
            if lhsTime != rhsTime {
                return lhsTime < rhsTime
            }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }

        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }

        return lhs.createdAt < rhs.createdAt
    }

    private static func urgencyRank(
        for task: PersistedTinyTaskItem,
        calendar: Calendar
    ) -> Int {
        switch urgency(for: task, calendar: calendar) {
        case .overdue:
            return 0
        case .today:
            return 1
        case .future:
            return 2
        case .none:
            return 3
        case .completed:
            return 4
        }
    }

    private static func compactDate(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    private static func endpointTitle(date: Date, time: Date?) -> String {
        guard let time else {
            return compactDate(date)
        }
        return "\(compactDate(date)) \(DateFormatting.clockTime24Hour(time))"
    }
}

private enum TinyTaskDateShortcut: CaseIterable, Identifiable {
    case none
    case today
    case tomorrow
    case inTwoDays
    case thisWeek
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .none:
            return "None"
        case .today:
            return "Today"
        case .tomorrow:
            return "Tomorrow"
        case .inTwoDays:
            return "In 2 days"
        case .thisWeek:
            return "This week"
        case .custom:
            return "Custom"
        }
    }
}

private enum TinyTaskReminderOption: CaseIterable, Identifiable {
    case atStart
    case atEnd
    case oneHourBefore
    case oneDayBefore
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .atStart:
            return "At start"
        case .atEnd:
            return "At end"
        case .oneHourBefore:
            return "1 hour before"
        case .oneDayBefore:
            return "1 day before"
        case .custom:
            return "Custom"
        }
    }

    func isAvailable(startDateTime: Date?, endDateTime: Date?) -> Bool {
        switch self {
        case .atStart:
            return startDateTime != nil
        case .atEnd, .oneHourBefore, .oneDayBefore:
            return endDateTime != nil
        case .custom:
            return true
        }
    }

    func reminderDate(
        startDateTime: Date?,
        endDateTime: Date?,
        calendar: Calendar = .current
    ) -> Date? {
        switch self {
        case .atStart:
            return startDateTime
        case .atEnd:
            return endDateTime
        case .oneHourBefore:
            guard let endDateTime else { return nil }
            return calendar.date(byAdding: .hour, value: -1, to: endDateTime) ?? endDateTime
        case .oneDayBefore:
            guard let endDateTime else { return nil }
            return calendar.date(byAdding: .day, value: -1, to: endDateTime) ?? endDateTime
        case .custom:
            return nil
        }
    }
}

struct TinyTaskEditSheet: View {
    let title: String
    var initialTitle: String
    var initialTargetDate: Date?
    var initialRangeStartDate: Date?
    var initialRangeStartTime: Date?
    var initialTargetTime: Date?
    var initialRemindAt: Date?
    var initialIsHighImportance: Bool
    var onCancel: () -> Void
    var onSave: (String, Date?, Date?, Date?, Bool, Date?, Date?) -> Void
    var onDuplicate: ((TinyTaskEditTarget) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool
    @State private var draftTitle: String
    @State private var targetDate: Date?
    @State private var rangeStartDate: Date?
    @State private var hasRangeStartTime: Bool
    @State private var rangeStartTime: Date
    @State private var customDate: Date
    @State private var hasTime: Bool
    @State private var targetTime: Date
    @State private var hasReminder: Bool
    @State private var reminderOption: TinyTaskReminderOption
    @State private var customReminderDate: Date
    @State private var isHighImportance: Bool
    @State private var isChoosingCustomDay = false
    @State private var isShowingCustomReminderPicker = false

    init(
        title: String,
        initialTitle: String,
        initialTargetDate: Date?,
        initialRangeStartDate: Date? = nil,
        initialRangeStartTime: Date? = nil,
        initialTargetTime: Date?,
        initialRemindAt: Date?,
        initialIsHighImportance: Bool = false,
        onCancel: @escaping () -> Void,
        onSave: @escaping (String, Date?, Date?, Date?, Bool, Date?, Date?) -> Void,
        onDuplicate: ((TinyTaskEditTarget) -> Void)? = nil
    ) {
        let calendar = Calendar.current
        let normalizedDate = initialTargetDate.map { calendar.startOfDay(for: $0) }
        let initialHasTime = normalizedDate != nil && initialTargetTime != nil
        let initialTargetTime = initialTargetTime ?? normalizedDate ?? Date()
        let initialMemoDateTime = Self.memoDateTime(
            targetDate: normalizedDate,
            hasTime: initialHasTime,
            targetTime: initialTargetTime
        )
        let normalizedRangeStartDate = initialRangeStartDate.map {
            calendar.startOfDay(for: $0)
        }
        let initialHasRangeStartTime = normalizedRangeStartDate != nil
            && initialRangeStartTime != nil
        let initialStartDateTime = Self.memoDateTime(
            targetDate: normalizedRangeStartDate,
            hasTime: initialHasRangeStartTime,
            targetTime: initialRangeStartTime ?? normalizedRangeStartDate ?? Date()
        )
        let initialReminderOption = Self.initialReminderOption(
            remindAt: initialRemindAt,
            startDateTime: initialStartDateTime,
            endDateTime: initialMemoDateTime
        )
        let reminderDate = initialRemindAt
            ?? initialStartDateTime
            ?? initialMemoDateTime
            ?? Self.defaultReminderDate()
        self.title = title
        self.initialTitle = initialTitle
        self.initialTargetDate = normalizedDate
        self.initialRangeStartDate = initialRangeStartDate
        self.initialRangeStartTime = initialRangeStartTime
        self.initialTargetTime = initialTargetTime
        self.initialRemindAt = initialRemindAt
        self.initialIsHighImportance = initialIsHighImportance
        self.onCancel = onCancel
        self.onSave = onSave
        self.onDuplicate = onDuplicate
        _draftTitle = State(initialValue: initialTitle)
        _targetDate = State(initialValue: normalizedDate)
        _rangeStartDate = State(initialValue: normalizedRangeStartDate)
        _hasRangeStartTime = State(initialValue: initialHasRangeStartTime)
        _rangeStartTime = State(
            initialValue: initialRangeStartTime
                ?? initialRangeStartDate
                ?? Self.defaultReminderDate()
        )
        _customDate = State(initialValue: normalizedDate ?? calendar.startOfDay(for: Date()))
        _hasTime = State(initialValue: initialHasTime)
        _targetTime = State(initialValue: initialTargetTime)
        _hasReminder = State(initialValue: initialRemindAt != nil)
        _reminderOption = State(initialValue: initialReminderOption)
        _customReminderDate = State(initialValue: reminderDate)
        _isHighImportance = State(initialValue: initialIsHighImportance)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Memo", text: $draftTitle)
                .textFieldStyle(.roundedBorder)
                .focused($isTitleFocused)

            memoTimingControls
            reminderControl
            highImportanceControl

            Spacer(minLength: 0)

            editorActionBar
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(minWidth: 280, idealWidth: 360, maxWidth: 420, minHeight: 160, alignment: .topLeading)
        .navigationTitle(title)
        .calendarControlTint(inheritedOnly: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    onCancel()
                    dismiss()
                }
            }

        }
        .onAppear {
            isTitleFocused = true
        }
        .onChange(of: hasReminder) { _, newValue in
            if newValue {
                reminderOption = defaultRelativeReminderOption
                customReminderDate = preferredCustomReminderDate
            }
        }
    }

    private func saveAndDismiss() {
        onSave(
            trimmedTitle,
            normalizedTargetDate,
            normalizedTargetDate == nil ? nil : (hasTime ? targetTime : nil),
            normalizedReminderDate,
            isHighImportance,
            normalizedRangeStartDate,
            normalizedRangeStartDate == nil
                ? nil
                : (hasRangeStartTime ? rangeStartTime : nil)
        )
        dismiss()
    }

    private var editorActionBar: some View {
        HStack(spacing: 10) {
            if let onDuplicate {
                Button("Duplicate") {
                    onDuplicate(currentDuplicateDraft)
                }
                .buttonStyle(.bordered)
            }

            Spacer(minLength: 0)

            Button("Save") {
                saveAndDismiss()
            }
            .calendarProminentButtonStyle()
            .disabled(trimmedTitle.isEmpty)
        }
        .padding(.top, 4)
    }

    private var currentDuplicateDraft: TinyTaskEditTarget {
        TinyTaskEditTarget(
            title: draftTitle,
            targetDate: normalizedTargetDate,
            rangeStartDate: normalizedRangeStartDate,
            rangeStartTime: normalizedRangeStartDate == nil
                ? nil
                : (hasRangeStartTime ? rangeStartTime : nil),
            targetTime: normalizedTargetDate == nil
                ? nil
                : (hasTime ? targetTime : nil),
            remindAt: reminderDateForDuplicate,
            isHighImportance: isHighImportance
        )
    }

    private var reminderDateForDuplicate: Date? {
        guard hasReminder else {
            return nil
        }
        return displayedReminderOption == .custom
            ? customReminderDate
            : calculatedReminderDate
    }

    private var memoTimingControls: some View {
        dateRangeControl
    }

    private var dateRangeControl: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                rangeBoundaryColumn(
                    title: "Start",
                    date: $rangeStartDate,
                    hasTime: $hasRangeStartTime,
                    time: $rangeStartTime
                )
                rangeBoundaryColumn(
                    title: "End",
                    date: $targetDate,
                    hasTime: $hasTime,
                    time: $targetTime
                )
            }

            VStack(spacing: 0) {
                rangeBoundaryColumn(
                    title: "Start",
                    date: $rangeStartDate,
                    hasTime: $hasRangeStartTime,
                    time: $rangeStartTime
                )
                Divider()
                rangeBoundaryColumn(
                    title: "End",
                    date: $targetDate,
                    hasTime: $hasTime,
                    time: $targetTime
                )
            }
        }
    }

    private func rangeBoundaryColumn(
        title: String,
        date: Binding<Date?>,
        hasTime: Binding<Bool>,
        time: Binding<Date>
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            optionalDateControl(title: title, date: date)
            boundaryTimeControl(date: date, hasTime: hasTime, time: time)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func boundaryTimeControl(
        date: Binding<Date?>,
        hasTime: Binding<Bool>,
        time: Binding<Date>
    ) -> some View {
        HStack(spacing: 6) {
            Text("When")
                .font(AppTypography.text(.caption, weight: .semibold))
                .foregroundStyle(.secondary)

            if hasTime.wrappedValue, date.wrappedValue != nil {
                DatePicker("When", selection: time, displayedComponents: [.hourAndMinute])
                    .labelsHidden()

                Button {
                    hasTime.wrappedValue = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.borderless)
            } else {
                Button("Add time") {
                    let day = date.wrappedValue ?? normalizedDay(Date())
                    date.wrappedValue = day
                    time.wrappedValue = Self.defaultTargetTime(on: day)
                    hasTime.wrappedValue = true
                }
                .font(AppTypography.text(.callout))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
    }

    private func optionalDateControl(title: String, date: Binding<Date?>) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(AppTypography.text(.caption, weight: .semibold))
                .foregroundStyle(.secondary)

            if date.wrappedValue != nil {
                DatePicker(
                    title,
                    selection: Binding(
                        get: { date.wrappedValue ?? Calendar.current.startOfDay(for: Date()) },
                        set: { date.wrappedValue = normalizedDay($0) }
                    ),
                    displayedComponents: [.date]
                )
                .labelsHidden()

                Button {
                    date.wrappedValue = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.borderless)
            } else {
                Button("Add date") {
                    date.wrappedValue = Calendar.current.startOfDay(for: Date())
                }
                .font(AppTypography.text(.callout))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var reminderControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Remind me at", isOn: $hasReminder)
                .font(AppTypography.text(.caption, weight: .semibold))

            if hasReminder {
                reminderOptions

                if displayedReminderOption == .custom {
                    customReminderControl
                } else if let reminderDate = calculatedReminderDate {
                    Text("Reminder: \(reminderDate.formatted(.dateTime.month(.abbreviated).day().hour().minute()))")
                        .font(AppTypography.text(.caption2))
                        .foregroundStyle(Color.secondary)
                }

                if !reminderOption.isAvailable(
                    startDateTime: memoStartDateTime,
                    endDateTime: memoDateTime
                ) {
                    Text("Add the corresponding Start or End day and When, or use Custom.")
                        .font(AppTypography.text(.caption2))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 4)
    }

    private var highImportanceControl: some View {
        Toggle("High importance", isOn: $isHighImportance)
            .font(AppTypography.text(.caption, weight: .semibold))
            .padding(.top, 2)
    }

    private var customReminderControl: some View {
        Button {
            isShowingCustomReminderPicker = true
        } label: {
            HStack(spacing: 8) {
                Text("Custom")
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Text(compactDateTimeTitle(customReminderDate))
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isShowingCustomReminderPicker) {
            customReminderPickerContent
        }
    }

    private var customReminderPickerContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker(
                "Reminder day",
                selection: $customReminderDate,
                displayedComponents: [.date]
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            .frame(minHeight: 260)

            HStack {
                Text("When")
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                DatePicker(
                    "Reminder time",
                    selection: $customReminderDate,
                    displayedComponents: [.hourAndMinute]
                )
                .labelsHidden()
            }

            Button("Done") {
                isShowingCustomReminderPicker = false
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(14)
        .frame(minWidth: 280, idealWidth: 320)
    }

    private var reminderOptions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(TinyTaskReminderOption.allCases) { option in
                    Button {
                        reminderOption = option
                        if option == .custom && initialRemindAt == nil {
                            customReminderDate = preferredCustomReminderDate
                        }
                    } label: {
                        Text(option.title)
                            .font(AppTypography.text(.caption, weight: .medium))
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isReminderOptionSelected(option) ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.10))
                            )
                            .foregroundStyle(isReminderOptionSelected(option) ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isReminderOptionAvailable(option))
                    .opacity(isReminderOptionAvailable(option) ? 1 : 0.45)
                }
            }
        }
    }

    private func apply(_ shortcut: TinyTaskDateShortcut) {
        switch shortcut {
        case .none:
            isChoosingCustomDay = false
            targetDate = nil
            hasTime = false
        case .today, .tomorrow, .inTwoDays, .thisWeek:
            isChoosingCustomDay = false
            let date = date(for: shortcut)
            targetDate = date
            if let date {
                customDate = date
            }
        case .custom:
            isChoosingCustomDay = true
            customDate = normalizedDay(targetDate ?? customDate)
            targetDate = customDate
        }
    }

    private func date(for shortcut: TinyTaskDateShortcut) -> Date? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())

        switch shortcut {
        case .none:
            return nil
        case .today:
            return today
        case .tomorrow:
            return calendar.date(byAdding: .day, value: 1, to: today).map(normalizedDay)
        case .inTwoDays:
            return calendar.date(byAdding: .day, value: 2, to: today).map(normalizedDay)
        case .thisWeek:
            let weekInterval = calendar.dateInterval(of: .weekOfYear, for: today)
            let weekStart = weekInterval?.start ?? today
            return calendar.date(byAdding: .day, value: 6, to: weekStart).map(normalizedDay)
        case .custom:
            return targetDate.map(normalizedDay)
        }
    }

    private var displayedReminderOption: TinyTaskReminderOption {
        if !isReminderOptionAvailable(reminderOption) {
            return .custom
        }

        return reminderOption
    }

    private func isReminderOptionSelected(_ option: TinyTaskReminderOption) -> Bool {
        displayedReminderOption == option
    }

    private func isReminderOptionAvailable(_ option: TinyTaskReminderOption) -> Bool {
        option.isAvailable(
            startDateTime: memoStartDateTime,
            endDateTime: memoDateTime
        )
    }

    private var normalizedTargetDate: Date? {
        targetDate.map(normalizedDay)
    }

    private var normalizedRangeStartDate: Date? {
        rangeStartDate.map(normalizedDay)
    }

    private var normalizedReminderDate: Date? {
        guard hasReminder else {
            return nil
        }

        let reminderDate: Date?
        if displayedReminderOption == .custom {
            reminderDate = customReminderDate
        } else {
            reminderDate = calculatedReminderDate
        }

        guard let reminderDate,
              reminderDate > Date()
        else {
            return nil
        }

        return reminderDate
    }

    private var calculatedReminderDate: Date? {
        reminderOption.reminderDate(
            startDateTime: memoStartDateTime,
            endDateTime: memoDateTime
        )
    }

    private var memoDateTime: Date? {
        Self.memoDateTime(
            targetDate: normalizedTargetDate,
            hasTime: hasTime,
            targetTime: targetTime
        )
    }

    private var memoStartDateTime: Date? {
        Self.memoDateTime(
            targetDate: normalizedRangeStartDate,
            hasTime: hasRangeStartTime,
            targetTime: rangeStartTime
        )
    }

    private var defaultRelativeReminderOption: TinyTaskReminderOption {
        if memoStartDateTime != nil {
            return .atStart
        }
        if memoDateTime != nil {
            return .atEnd
        }
        return .custom
    }

    private var preferredCustomReminderDate: Date {
        if let memoStartDateTime {
            return memoStartDateTime
        }

        let fallbackTime = Self.defaultReminderDate()
        if let normalizedRangeStartDate {
            return Self.date(on: normalizedRangeStartDate, usingTimeFrom: fallbackTime)
        }

        if let memoDateTime {
            return memoDateTime
        }

        if let normalizedTargetDate {
            return Self.date(on: normalizedTargetDate, usingTimeFrom: fallbackTime)
        }

        return fallbackTime
    }

    private func normalizedDay(_ date: Date) -> Date {
        Calendar.current.startOfDay(for: date)
    }

    private var trimmedTitle: String {
        draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func defaultReminderDate() -> Date {
        Date().addingTimeInterval(60 * 60)
    }

    private static func date(on day: Date, usingTimeFrom time: Date) -> Date {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(
            bySettingHour: components.hour ?? 0,
            minute: components.minute ?? 0,
            second: 0,
            of: day
        ) ?? time
    }

    private func compactDateTimeTitle(_ date: Date) -> String {
        "\(compactDateTitle(date)) · \(compactTimeTitle(date))"
    }

    private func compactDateTitle(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today"
        }

        if calendar.isDateInTomorrow(date) {
            return "Tomorrow"
        }

        let currentYear = calendar.component(.year, from: Date())
        let targetYear = calendar.component(.year, from: date)
        if currentYear == targetYear {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }

        return date.formatted(.dateTime.year().month(.abbreviated).day())
    }

    private func compactTimeTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private static func defaultTargetTime(on day: Date) -> Date {
        let calendar = Calendar.current
        let now = Date()
        let components = calendar.dateComponents([.hour, .minute], from: now)
        return calendar.date(
            bySettingHour: components.hour ?? 9,
            minute: components.minute ?? 0,
            second: 0,
            of: day
        ) ?? now
    }

    private static func memoDateTime(
        targetDate: Date?,
        hasTime: Bool,
        targetTime: Date
    ) -> Date? {
        guard hasTime,
              let targetDate
        else {
            return nil
        }

        let calendar = Calendar.current
        let components = calendar.dateComponents([.hour, .minute], from: targetTime)
        return calendar.date(
            bySettingHour: components.hour ?? 0,
            minute: components.minute ?? 0,
            second: 0,
            of: targetDate
        )
    }

    private static func initialReminderOption(
        remindAt: Date?,
        startDateTime: Date?,
        endDateTime: Date?
    ) -> TinyTaskReminderOption {
        guard let remindAt else {
            if startDateTime != nil {
                return .atStart
            }
            return endDateTime == nil ? .custom : .atEnd
        }

        for option in TinyTaskReminderOption.allCases where option != .custom {
            guard let optionDate = option.reminderDate(
                startDateTime: startDateTime,
                endDateTime: endDateTime
            ) else {
                continue
            }
            if abs(optionDate.timeIntervalSince(remindAt)) < 60 {
                return option
            }
        }

        return .custom
    }
}
