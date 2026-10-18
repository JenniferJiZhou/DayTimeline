import SwiftUI
#if os(macOS)
import AppKit
#endif

struct MatrixCellKey: Hashable {
    var rowID: UUID
    var periodID: UUID
}

struct MatrixCellDescriptor: Identifiable, Hashable {
    enum ID: Hashable {
        case matrixItem(UUID)
        case deadlineOccurrence(String)
    }

    enum Source: Hashable {
        case matrixItem(MatrixItemSnapshot)
        case deadline(DeadlineOccurrence)
    }

    var id: ID
    var rowID: UUID
    var periodID: UUID
    var title: String
    var kind: MatrixCardKind
    var sortOrder: Double
    var date: Date?
    var isOverdue = false
    var source: Source

}

struct PendingMatrixCompletion {
    var token: UUID
    var card: MatrixCellDescriptor
    var originalIndex: Int
}

enum MatrixDeadlineProjection {
    enum UnresolvedReason: Hashable {
        case missingRow
        case ambiguousRow
        case missingPeriod
        case ambiguousPeriod
    }

    struct Unresolved: Identifiable, Hashable {
        var occurrence: DeadlineOccurrence
        var reason: UnresolvedReason

        var id: String { occurrence.id }
    }

    struct Result {
        var descriptorsByCell: [MatrixCellKey: [MatrixCellDescriptor]]
        var unresolvedDeadlines: [Unresolved]
    }

    @MainActor
    static func make(
        matrix: MatrixConfigurationDraft,
        rows: [MatrixRowSnapshot],
        periods: [MatrixPeriodSnapshot],
        items: [MatrixItemSnapshot],
        calendarStore: CalendarStore,
        pendingCompletionIDs: Set<MatrixCellDescriptor.ID>,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Result {
        guard matrix.startDate < matrix.endDateExclusive else {
            return make(
                rows: rows,
                periods: periods,
            items: items,
            deadlineOccurrences: [],
            pendingCompletionIDs: pendingCompletionIDs,
            now: now
            )
        }

        let interval = DateInterval(
            start: matrix.startDate,
            end: matrix.endDateExclusive
        )
        let deadlineOccurrences = calendarStore.deadlineOccurrences(
            in: interval,
            calendar: calendar
        )
        return make(
            rows: rows,
            periods: periods,
            items: items,
            deadlineOccurrences: deadlineOccurrences,
            pendingCompletionIDs: pendingCompletionIDs,
            now: now
        )
    }

    static func make(
        rows: [MatrixRowSnapshot],
        periods: [MatrixPeriodSnapshot],
        items: [MatrixItemSnapshot],
        deadlineOccurrences: [DeadlineOccurrence],
        pendingCompletionIDs: Set<MatrixCellDescriptor.ID>,
        now: Date = .now
    ) -> Result {
        let rowByID = rows.reduce(into: [UUID: MatrixRowSnapshot]()) { result, row in
            result[row.id] = result[row.id] ?? row
        }
        let validPeriodIDs = Set(periods.map(\.id))
        let rowsByCategoryID = Dictionary(grouping: rows, by: \.lifeCategoryID)
        let periodsAreValid = (try? MatrixPeriodPolicy.validate(periods)) != nil
        if !periodsAreValid {
            return Result(
                descriptorsByCell: [:],
                unresolvedDeadlines: deadlineOccurrences.map {
                    Unresolved(occurrence: $0, reason: .ambiguousPeriod)
                }
            )
        }
        var descriptorsByCell: [MatrixCellKey: [MatrixCellDescriptor]] = [:]
        var unresolvedDeadlines: [Unresolved] = []

        for item in items {
            let descriptorID = MatrixCellDescriptor.ID.matrixItem(item.id)
            let isPending = pendingCompletionIDs.contains(descriptorID)
            guard MatrixPresentationPolicy.isNormallyVisible(status: item.status) || isPending,
                  let rowID = item.rowID,
                  let row = rowByID[rowID],
                  row.lifeCategoryID == item.lifeCategoryID,
                  let periodID = item.currentPeriodID,
                  validPeriodIDs.contains(periodID)
            else {
                continue
            }

            let kind: MatrixCardKind = item.status == .catchUp
                || (item.status == .completed && item.originalPeriodID != item.currentPeriodID)
                ? .catchUp
                : .planned
            let descriptor = MatrixCellDescriptor(
                id: descriptorID,
                rowID: rowID,
                periodID: periodID,
                title: item.title,
                kind: kind,
                sortOrder: item.sortOrder,
                date: item.placementStartDate,
                source: .matrixItem(item)
            )
            descriptorsByCell[MatrixCellKey(rowID: rowID, periodID: periodID), default: []]
                .append(descriptor)
        }

        for occurrence in deadlineOccurrences {
            let descriptorID = MatrixCellDescriptor.ID.deadlineOccurrence(occurrence.id)
            guard !occurrence.isCompleted || pendingCompletionIDs.contains(descriptorID) else {
                continue
            }
            guard let matchingRows = rowsByCategoryID[occurrence.deadline.category.id] else {
                unresolvedDeadlines.append(Unresolved(occurrence: occurrence, reason: .missingRow))
                continue
            }
            guard matchingRows.count == 1, let row = matchingRows.first else {
                unresolvedDeadlines.append(Unresolved(occurrence: occurrence, reason: .ambiguousRow))
                continue
            }
            guard let periodID = MatrixPlacementPolicy.periodID(
                for: occurrence.occurrenceDueDate,
                periods: periods
            ) else {
                unresolvedDeadlines.append(Unresolved(occurrence: occurrence, reason: .missingPeriod))
                continue
            }

            let descriptor = MatrixCellDescriptor(
                id: descriptorID,
                rowID: row.id,
                periodID: periodID,
                title: occurrence.deadline.title,
                kind: .deadline,
                sortOrder: 0,
                date: occurrence.occurrenceDueDate,
                isOverdue: occurrence.occurrenceDueDate < now,
                source: .deadline(occurrence)
            )
            descriptorsByCell[MatrixCellKey(rowID: row.id, periodID: periodID), default: []]
                .append(descriptor)
        }

        return Result(
            descriptorsByCell: descriptorsByCell,
            unresolvedDeadlines: unresolvedDeadlines
        )
    }
}

struct MatrixProjectionRevisionKey: Hashable {
    var configurationRevision: UInt64
    var itemRevision: UInt64
    var deadlineRevision: UInt64
    var clockMinute: Int64 = 0
    var pendingTokens: [UUID]
    var conflictState: MatrixConflictState?
}

@MainActor
final class MatrixGridCellProjectionState: ObservableObject {
    let key: MatrixCellKey
    @Published private(set) var descriptors: [MatrixCellDescriptor] = []

    init(key: MatrixCellKey) {
        self.key = key
    }

    func publish(_ descriptors: [MatrixCellDescriptor]) {
        guard self.descriptors != descriptors else { return }
        self.descriptors = descriptors
    }
}

@MainActor
final class MatrixGridRowProjectionState: ObservableObject {
    let rowID: UUID
    @Published private(set) var maximumCardCount = 0

    init(rowID: UUID) {
        self.rowID = rowID
    }

    func publish(maximumCardCount: Int) {
        guard self.maximumCardCount != maximumCardCount else { return }
        self.maximumCardCount = maximumCardCount
    }
}

@MainActor
final class MatrixGridProjectionModel: ObservableObject {
    @Published private(set) var unresolvedDeadlines: [MatrixDeadlineProjection.Unresolved] = []

    private var cache = MatrixCellProjectionCache<
        MatrixCellKey,
        MatrixCellDescriptor.ID,
        MatrixCellDescriptor
    >()
    private var cellStates: [MatrixCellKey: MatrixGridCellProjectionState] = [:]
    private var rowStates: [UUID: MatrixGridRowProjectionState] = [:]
    private var deadlineDescriptorIDs: Set<MatrixCellDescriptor.ID> = []
    private var lastPendingIDs: Set<MatrixCellDescriptor.ID> = []
    private var lastRevision: MatrixProjectionRevisionKey?

    var descriptorsByCell: [MatrixCellKey: [MatrixCellDescriptor]] {
        cache.valuesByCell
    }

    func cellState(for key: MatrixCellKey) -> MatrixGridCellProjectionState {
        if let existing = cellStates[key] { return existing }
        let state = MatrixGridCellProjectionState(key: key)
        state.publish(cache.valuesByCell[key] ?? [])
        cellStates[key] = state
        return state
    }

    func rowState(for rowID: UUID) -> MatrixGridRowProjectionState {
        if let existing = rowStates[rowID] { return existing }
        let state = MatrixGridRowProjectionState(rowID: rowID)
        rowStates[rowID] = state
        return state
    }

    func update(
        revision: MatrixProjectionRevisionKey,
        matrix: MatrixConfigurationDraft,
        rows: [MatrixRowSnapshot],
        periods: [MatrixPeriodSnapshot],
        items: [MatrixItemSnapshot],
        changedItemIDs: Set<UUID>,
        calendarStore: CalendarStore,
        pendingCompletions: [MatrixCellDescriptor.ID: PendingMatrixCompletion],
        now: Date = .now
    ) {
        guard lastRevision != revision else { return }
        let previousRevision = lastRevision
        let pendingIDs = Set(pendingCompletions.keys)
        let requiresFullProjection = previousRevision == nil
            || previousRevision?.configurationRevision != revision.configurationRevision
            || previousRevision?.conflictState != revision.conflictState

        var affectedCells = Set<MatrixCellKey>()
        if revision.conflictState?.requiresMatrixEdit == true {
            affectedCells = cache.reconcile([], sortedBy: Self.descriptorPrecedes)
            deadlineDescriptorIDs = []
            if !unresolvedDeadlines.isEmpty { unresolvedDeadlines = [] }
        } else if requiresFullProjection {
            let result = MatrixDeadlineProjection.make(
                matrix: matrix,
                rows: rows,
                periods: periods,
                items: items,
                calendarStore: calendarStore,
                pendingCompletionIDs: pendingIDs,
                now: now
            )
            let projected = Self.restoringPendingCards(
                in: result.descriptorsByCell,
                pendingCompletions: pendingCompletions
            )
            let entries = projected.flatMap { key, descriptors in
                descriptors.map { MatrixProjectionCacheEntry(id: $0.id, cell: key, value: $0) }
            }
            affectedCells = cache.reconcile(entries, sortedBy: Self.descriptorPrecedes)
            deadlineDescriptorIDs = Set(entries.compactMap {
                if case .deadlineOccurrence = $0.id { return $0.id }
                return nil
            })
            if unresolvedDeadlines != result.unresolvedDeadlines {
                unresolvedDeadlines = result.unresolvedDeadlines
            }
        } else {
            let pendingChanges = lastPendingIDs.symmetricDifference(pendingIDs)
            if previousRevision?.itemRevision != revision.itemRevision || !pendingChanges.isEmpty {
                let itemIDs = changedItemIDs.union(pendingChanges.compactMap {
                    if case let .matrixItem(id) = $0 { return id }
                    return nil
                })
                let mutations = itemIDs.map { itemID -> MatrixProjectionCacheMutation<MatrixCellKey, MatrixCellDescriptor.ID, MatrixCellDescriptor> in
                    let descriptorID = MatrixCellDescriptor.ID.matrixItem(itemID)
                    if let pending = pendingCompletions[descriptorID] {
                        return .upsert(.init(
                            id: descriptorID,
                            cell: .init(rowID: pending.card.rowID, periodID: pending.card.periodID),
                            value: pending.card
                        ))
                    }
                    guard let item = items.first(where: { $0.id == itemID }),
                          let descriptor = Self.itemDescriptor(item, rows: rows, periods: periods)
                    else { return .remove(descriptorID) }
                    return .upsert(.init(
                        id: descriptorID,
                        cell: .init(rowID: descriptor.rowID, periodID: descriptor.periodID),
                        value: descriptor
                    ))
                }
                affectedCells.formUnion(cache.apply(mutations, sortedBy: Self.descriptorPrecedes))
            }

            let deadlineNeedsRefresh = previousRevision?.deadlineRevision != revision.deadlineRevision
                || previousRevision?.clockMinute != revision.clockMinute
                || pendingChanges.contains { if case .deadlineOccurrence = $0 { return true }; return false }
            if deadlineNeedsRefresh {
                let result = MatrixDeadlineProjection.make(
                    matrix: matrix,
                    rows: rows,
                    periods: periods,
                    items: [],
                    calendarStore: calendarStore,
                    pendingCompletionIDs: pendingIDs,
                    now: now
                )
                let projected = Self.restoringPendingCards(
                    in: result.descriptorsByCell,
                    pendingCompletions: pendingCompletions.filter {
                        if case .deadlineOccurrence = $0.key { return true }
                        return false
                    }
                )
                let entries = projected.flatMap { key, descriptors in
                    descriptors.map { MatrixProjectionCacheEntry(id: $0.id, cell: key, value: $0) }
                }
                let nextIDs = Set(entries.map(\.id))
                var mutations = entries.map {
                    MatrixProjectionCacheMutation.upsert($0)
                }
                mutations.append(contentsOf: deadlineDescriptorIDs.subtracting(nextIDs).map {
                    MatrixProjectionCacheMutation.remove($0)
                })
                affectedCells.formUnion(cache.apply(mutations, sortedBy: Self.descriptorPrecedes))
                deadlineDescriptorIDs = nextIDs
                if unresolvedDeadlines != result.unresolvedDeadlines {
                    unresolvedDeadlines = result.unresolvedDeadlines
                }
            }
        }

        publish(affectedCells: affectedCells, periods: periods)
        lastPendingIDs = pendingIDs
        lastRevision = revision
    }

    private func publish(affectedCells: Set<MatrixCellKey>, periods: [MatrixPeriodSnapshot]) {
        for key in affectedCells {
            cellState(for: key).publish(cache.valuesByCell[key] ?? [])
        }
        for rowID in Set(affectedCells.map(\.rowID)) {
            let maximum = periods.lazy
                .map { self.cache.valuesByCell[.init(rowID: rowID, periodID: $0.id)]?.count ?? 0 }
                .max() ?? 0
            rowState(for: rowID).publish(maximumCardCount: maximum)
        }
    }

    private static func itemDescriptor(
        _ item: MatrixItemSnapshot,
        rows: [MatrixRowSnapshot],
        periods: [MatrixPeriodSnapshot]
    ) -> MatrixCellDescriptor? {
        guard MatrixPresentationPolicy.isNormallyVisible(status: item.status),
              let rowID = item.rowID,
              rows.first(where: { $0.id == rowID })?.lifeCategoryID == item.lifeCategoryID,
              let periodID = item.currentPeriodID,
              periods.contains(where: { $0.id == periodID })
        else { return nil }
        let kind: MatrixCardKind = item.status == .catchUp ? .catchUp : .planned
        return MatrixCellDescriptor(
            id: .matrixItem(item.id),
            rowID: rowID,
            periodID: periodID,
            title: item.title,
            kind: kind,
            sortOrder: item.sortOrder,
            date: item.placementStartDate,
            source: .matrixItem(item)
        )
    }

    private static func descriptorPrecedes(
        _ lhs: MatrixCellDescriptor,
        _ rhs: MatrixCellDescriptor
    ) -> Bool {
        if lhs.kind != rhs.kind {
            return lhs.kind.rawValue < rhs.kind.rawValue
        }
        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }
        if lhs.date != rhs.date {
            return (lhs.date ?? .distantFuture) < (rhs.date ?? .distantFuture)
        }
        return stableIdentifier(lhs.id) < stableIdentifier(rhs.id)
    }

    private static func stableIdentifier(_ id: MatrixCellDescriptor.ID) -> String {
        switch id {
        case let .matrixItem(value):
            return "item-\(value.uuidString)"
        case let .deadlineOccurrence(value):
            return value
        }
    }

    private static func restoringPendingCards(
        in descriptorsByCell: [MatrixCellKey: [MatrixCellDescriptor]],
        pendingCompletions: [MatrixCellDescriptor.ID: PendingMatrixCompletion]
    ) -> [MatrixCellKey: [MatrixCellDescriptor]] {
        var result = descriptorsByCell
        for pending in pendingCompletions.values {
            let key = MatrixCellKey(rowID: pending.card.rowID, periodID: pending.card.periodID)
            var descriptors = result[key, default: []]
            descriptors.removeAll { $0.id == pending.card.id }
            let insertionIndex = min(max(0, pending.originalIndex), descriptors.count)
            descriptors.insert(pending.card, at: insertionIndex)
            result[key] = descriptors
        }
        return result
    }
}

struct MatrixGridScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGSize = .zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

struct MatrixGridView: View {
    private let calendarStore: CalendarStore
    @ObservedObject private var projectionModel: MatrixGridProjectionModel

    private let rows: [MatrixRowSnapshot]
    private let periods: [MatrixPeriodSnapshot]
    private let showPeriodDateRanges: Bool
    private let pendingCompletions: [MatrixCellDescriptor.ID: PendingMatrixCompletion]
    private let onAddItem: (UUID, UUID) -> Void
    private let onSelectMatrixItem: (MatrixItemSnapshot) -> Void
    private let onToggleCompletion: (MatrixCellDescriptor, Int) -> Void
    private let onMigrateItem: (MatrixItemSnapshot, UUID) -> Void
    private let onSkipItem: (MatrixItemSnapshot) -> Void
    private let onDeleteItem: (MatrixItemSnapshot) -> Void
    private let onEditRow: (UUID) -> Void
    private let onEditPeriod: (UUID) -> Void

    @State private var expandedRowIDs: Set<UUID> = []
    @State private var scrollOffset: CGSize = .zero
    @State private var selectedDeadlineDetail: DeadlineItem?
    @State private var pendingEditDeadline: DeadlineItem?
    @State private var selectedDeadlineEditor: DeadlineItem?

    private let rowHeaderWidth: CGFloat = 156
    private let columnWidth: CGFloat = 168
    private var columnHeaderHeight: CGFloat { showPeriodDateRanges ? 68 : 52 }
    private let coordinateSpaceName = "MatrixGridScrollSpace"

    init(
        calendarStore: CalendarStore,
        projectionModel: MatrixGridProjectionModel,
        rows: [MatrixRowSnapshot],
        periods: [MatrixPeriodSnapshot],
        showPeriodDateRanges: Bool = false,
        pendingCompletions: [MatrixCellDescriptor.ID: PendingMatrixCompletion] = [:],
        onAddItem: @escaping (UUID, UUID) -> Void = { _, _ in },
        onSelectMatrixItem: @escaping (MatrixItemSnapshot) -> Void = { _ in },
        onToggleCompletion: @escaping (MatrixCellDescriptor, Int) -> Void = { _, _ in },
        onMigrateItem: @escaping (MatrixItemSnapshot, UUID) -> Void = { _, _ in },
        onSkipItem: @escaping (MatrixItemSnapshot) -> Void = { _ in },
        onDeleteItem: @escaping (MatrixItemSnapshot) -> Void = { _ in },
        onEditRow: @escaping (UUID) -> Void = { _ in },
        onEditPeriod: @escaping (UUID) -> Void = { _ in }
    ) {
        self.calendarStore = calendarStore
        _projectionModel = ObservedObject(wrappedValue: projectionModel)
        self.rows = rows
        self.periods = periods
        self.showPeriodDateRanges = showPeriodDateRanges
        self.pendingCompletions = pendingCompletions
        self.onAddItem = onAddItem
        self.onSelectMatrixItem = onSelectMatrixItem
        self.onToggleCompletion = onToggleCompletion
        self.onMigrateItem = onMigrateItem
        self.onSkipItem = onSkipItem
        self.onDeleteItem = onDeleteItem
        self.onEditRow = onEditRow
        self.onEditPeriod = onEditPeriod
    }

    private var unresolvedDeadlines: [MatrixDeadlineProjection.Unresolved] {
        projectionModel.unresolvedDeadlines
    }

    private var currentPeriodID: UUID? {
        MatrixGridInteractionPolicy.currentPeriodID(now: .now, periods: periods)
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    ScrollView([.horizontal, .vertical]) {
                        scrollContent(minHeight: viewport.size.height)
                    }
                    .defaultScrollAnchor(.topLeading)

                    Button {
                        guard let currentPeriodID else { return }
                        withAnimation { proxy.scrollTo(currentPeriodID, anchor: .top) }
                    } label: {
                        Label("Current Period", systemImage: "scope")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(currentPeriodID == nil)
                    .padding(12)
                }
            }
        }
        .coordinateSpace(name: coordinateSpaceName)
        .modifier(MatrixGridIOSPreferenceOffsetModifier(scrollOffset: $scrollOffset))
        .overlay(alignment: .topLeading) { topHeaderOverlay }
        .overlay(alignment: .topLeading) { leftHeaderOverlay }
        .overlay(alignment: .topLeading) { cornerOverlay }
        .background(Color.secondary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
        }
        .accessibilityValue(unresolvedDeadlines.isEmpty ? "" : "Some deadlines need Matrix placement")
        .sheet(item: $selectedDeadlineDetail, onDismiss: openPendingDeadlineEditor) { deadline in
            NavigationStack {
                DeadlineDetailView(
                    store: calendarStore,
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
    }

    private func scrollContent(minHeight: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            gridRows
            scrollOffsetMarkers
        }
        .frame(minWidth: gridWidth, maxWidth: gridWidth, minHeight: minHeight, alignment: .topLeading)
    }

    private var gridRows: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            columnAnchors
            ForEach(rows) { row in
                projectedRow(for: row)
            }
        }
        .frame(width: gridWidth, alignment: .leading)
    }

    private var columnAnchors: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: rowHeaderWidth)
            ForEach(periods) { period in
                Color.clear
                    .frame(width: columnWidth, height: columnHeaderHeight)
                    .id(period.id)
            }
        }
    }

    @ViewBuilder
    private var scrollOffsetMarkers: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .named(coordinateSpaceName)).origin
            Color.clear.preference(
                key: MatrixGridScrollOffsetPreferenceKey.self,
                value: CGSize(width: origin.x, height: origin.y)
            )
        }
        .frame(width: 1, height: 1)

#if os(macOS)
        MatrixGridMacScrollObserver(offset: $scrollOffset)
            .frame(width: 1, height: 1)
#endif
    }

    private func projectedRow(for row: MatrixRowSnapshot) -> MatrixGridProjectedRow {
        MatrixGridProjectedRow(
            row: row,
            periods: periods,
            projectionModel: projectionModel,
            rowState: projectionModel.rowState(for: row.id),
            isExpanded: expandedRowIDs.contains(row.id),
            currentPeriodID: currentPeriodID,
            pendingCompletionIDs: Set(pendingCompletions.keys),
            rowHeaderWidth: rowHeaderWidth,
            columnWidth: columnWidth,
            gridWidth: gridWidth,
            onExpand: {
                expandedRowIDs = MatrixGridInteractionPolicy.toggling(
                    rowID: row.id,
                    in: expandedRowIDs
                )
            },
            onAddItem: onAddItem,
            onSelectMatrixItem: onSelectMatrixItem,
            onSelectDeadline: { selectedDeadlineDetail = $0.displayDeadline },
            onToggleCompletion: onToggleCompletion,
            onMigrateItem: onMigrateItem,
            onSkipItem: onSkipItem,
            onDeleteItem: onDeleteItem
        )
    }

    private var topHeaderOverlay: some View {
        LazyHStack(spacing: 0) {
            Color.clear.frame(width: rowHeaderWidth)
            ForEach(periods) { period in
                let presentation = MatrixPeriodHeaderPolicy.presentation(
                    for: period,
                    showDateRanges: showPeriodDateRanges
                )
                VStack(spacing: 3) {
                    if let dateRange = presentation.dateRange {
                        Text(dateRange)
                            .font(AppTypography.number(.caption2))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 6)
                    }
                    Text(presentation.title)
                        .font(AppTypography.text(.caption, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                    .frame(width: columnWidth, height: columnHeaderHeight, alignment: .center)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { onEditPeriod(period.id) }
                    .background(
                        period.id == currentPeriodID
                            ? Color.accentColor.opacity(0.16)
                            : Color.clear,
                        in: Rectangle()
                    )
                    .background(.background)
                    .matrixGridBoundaries()
            }
        }
        .offset(x: scrollOffset.width)
        .frame(width: gridWidth, height: columnHeaderHeight, alignment: .topLeading)
    }

    private var leftHeaderOverlay: some View {
        LazyVStack(spacing: 0) {
            Color.clear.frame(height: columnHeaderHeight)
            ForEach(rows) { row in
                MatrixGridProjectedRowHeader(
                    row: row,
                    rowState: projectionModel.rowState(for: row.id),
                    isExpanded: expandedRowIDs.contains(row.id),
                    width: rowHeaderWidth,
                    onCollapse: {
                        expandedRowIDs = MatrixGridInteractionPolicy.toggling(
                            rowID: row.id,
                            in: expandedRowIDs
                        )
                    },
                    onEdit: { onEditRow(row.id) }
                )
            }
        }
        .offset(y: scrollOffset.height)
        .frame(width: rowHeaderWidth, alignment: .topLeading)
    }

    private var cornerOverlay: some View {
        Text("Task")
            .font(AppTypography.text(.caption, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(width: rowHeaderWidth, height: columnHeaderHeight, alignment: .center)
            .background(.background)
            .matrixGridBoundaries()
    }

    private var gridWidth: CGFloat {
        rowHeaderWidth + CGFloat(periods.count) * columnWidth
    }

    private func openPendingDeadlineEditor() {
        guard let deadline = pendingEditDeadline else { return }
        pendingEditDeadline = nil
        DispatchQueue.main.async {
            selectedDeadlineEditor = deadline
        }
    }

    @ViewBuilder
    private func deadlineEditView(for deadline: DeadlineItem) -> some View {
        if let currentDeadline = calendarStore.deadline(id: deadline.id) {
            EditDeadlineView(
                store: calendarStore,
                deadline: currentDeadline,
                occurrenceDueDate: deadline.dueDate
            )
        } else {
            MissingDeadlineView()
        }
    }
}

private struct MatrixGridIOSPreferenceOffsetModifier: ViewModifier {
    @Binding var scrollOffset: CGSize

    @ViewBuilder
    func body(content: Content) -> some View {
#if os(macOS)
        content
#else
        content.onPreferenceChange(MatrixGridScrollOffsetPreferenceKey.self) {
            scrollOffset = $0
        }
#endif
    }
}

#if os(macOS)
private struct MatrixGridMacScrollObserver: NSViewRepresentable {
    @Binding var offset: CGSize

    func makeCoordinator() -> Coordinator { Coordinator(offset: $offset) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { context.coordinator.attach(to: view) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.offset = $offset
        DispatchQueue.main.async { context.coordinator.attach(to: view) }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Coordinator {
        var offset: Binding<CGSize>
        private weak var scrollView: NSScrollView?
        private weak var contentOriginMarker: NSView?
        private var observer: NSObjectProtocol?

        init(offset: Binding<CGSize>) { self.offset = offset }

        func attach(to view: NSView) {
            guard let found = sequence(first: view.superview, next: { $0?.superview })
                    .compactMap({ $0 as? NSScrollView })
                    .first
            else { return }
            if scrollView === found {
                contentOriginMarker = view
                publish()
                return
            }
            detach()
            scrollView = found
            contentOriginMarker = view
            found.contentView.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: found.contentView,
                queue: .main
            ) { [weak self] _ in self?.publish() }
            publish()
        }

        func detach() {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
            }
            observer = nil
            contentOriginMarker = nil
            scrollView = nil
        }

        private func publish() {
            guard let scrollView, let contentOriginMarker else { return }
            offset.wrappedValue = MatrixGridPinnedHeaderOffset.offset(
                contentOriginMarker: contentOriginMarker,
                in: scrollView
            )
        }

        deinit { detach() }
    }
}
#endif

private enum MatrixGridMetrics {
    static func rowHeight(maximumCount: Int, isExpanded: Bool) -> CGFloat {
        let collapsedLimit = 4
        let visibleCount = isExpanded ? maximumCount : min(collapsedLimit, maximumCount)
        let hasMore = !isExpanded && maximumCount > collapsedLimit
        return max(64, 16 + CGFloat(visibleCount) * 30 + (hasMore ? 24 : 0))
    }
}

private struct MatrixGridProjectedRow: View {
    var row: MatrixRowSnapshot
    var periods: [MatrixPeriodSnapshot]
    var projectionModel: MatrixGridProjectionModel
    @ObservedObject var rowState: MatrixGridRowProjectionState
    var isExpanded: Bool
    var currentPeriodID: UUID?
    var pendingCompletionIDs: Set<MatrixCellDescriptor.ID>
    var rowHeaderWidth: CGFloat
    var columnWidth: CGFloat
    var gridWidth: CGFloat
    var onExpand: () -> Void
    var onAddItem: (UUID, UUID) -> Void
    var onSelectMatrixItem: (MatrixItemSnapshot) -> Void
    var onSelectDeadline: (DeadlineOccurrence) -> Void
    var onToggleCompletion: (MatrixCellDescriptor, Int) -> Void
    var onMigrateItem: (MatrixItemSnapshot, UUID) -> Void
    var onSkipItem: (MatrixItemSnapshot) -> Void
    var onDeleteItem: (MatrixItemSnapshot) -> Void

    private var height: CGFloat {
        MatrixGridMetrics.rowHeight(
            maximumCount: rowState.maximumCardCount,
            isExpanded: isExpanded
        )
    }

    var body: some View {
        LazyHStack(spacing: 0) {
            Color.clear.frame(width: rowHeaderWidth)
            ForEach(periods) { period in
                MatrixGridCell(
                    projectionState: projectionModel.cellState(
                        for: .init(rowID: row.id, periodID: period.id)
                    ),
                    isExpanded: isExpanded,
                    isCurrentPeriod: period.id == currentPeriodID,
                    periods: periods,
                    pendingCompletionIDs: pendingCompletionIDs,
                    width: columnWidth,
                    height: height,
                    onExpand: onExpand,
                    onAddItem: { onAddItem(row.id, period.id) },
                    onSelectMatrixItem: onSelectMatrixItem,
                    onSelectDeadline: onSelectDeadline,
                    onToggleCompletion: onToggleCompletion,
                    onMigrateItem: onMigrateItem,
                    onSkipItem: onSkipItem,
                    onDeleteItem: onDeleteItem
                )
            }
        }
        .frame(width: gridWidth, height: height, alignment: .leading)
    }
}

private struct MatrixGridProjectedRowHeader: View {
    var row: MatrixRowSnapshot
    @ObservedObject var rowState: MatrixGridRowProjectionState
    var isExpanded: Bool
    var width: CGFloat
    var onCollapse: () -> Void
    var onEdit: () -> Void

    var body: some View {
        VStack(alignment: .center, spacing: 3) {
            Text(row.name)
                .font(AppTypography.text(.subheadline, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if isExpanded {
                Button("Show less", action: onCollapse)
                    .buttonStyle(.plain)
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(
            width: width,
            height: MatrixGridMetrics.rowHeight(
                maximumCount: rowState.maximumCardCount,
                isExpanded: isExpanded
            ),
            alignment: .center
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onEdit)
        .background(.background)
        .matrixGridBoundaries()
    }
}

private struct MatrixGridCell: View {
    @ObservedObject var projectionState: MatrixGridCellProjectionState
    var isExpanded: Bool
    var isCurrentPeriod: Bool
    var periods: [MatrixPeriodSnapshot]
    var pendingCompletionIDs: Set<MatrixCellDescriptor.ID>
    var width: CGFloat
    var height: CGFloat
    var onExpand: () -> Void
    var onAddItem: () -> Void
    var onSelectMatrixItem: (MatrixItemSnapshot) -> Void
    var onSelectDeadline: (DeadlineOccurrence) -> Void
    var onToggleCompletion: (MatrixCellDescriptor, Int) -> Void
    var onMigrateItem: (MatrixItemSnapshot, UUID) -> Void
    var onSkipItem: (MatrixItemSnapshot) -> Void
    var onDeleteItem: (MatrixItemSnapshot) -> Void

    @State private var isHovering = false

    private var descriptors: [MatrixCellDescriptor] {
        let limit = isExpanded ? Int.max : 4
        return Array(projectionState.descriptors.prefix(limit))
    }

    private var hiddenCount: Int {
        max(0, projectionState.descriptors.count - descriptors.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(descriptors.enumerated()), id: \.element.id) { index, descriptor in
                MatrixGridCardView(
                    descriptor: descriptor,
                    height: 30,
                    isPendingCompletion: pendingCompletionIDs.contains(descriptor.id),
                    laterPeriods: laterPeriods(for: descriptor),
                    onSelectMatrixItem: onSelectMatrixItem,
                    onSelectDeadline: onSelectDeadline,
                    onToggleCompletion: { onToggleCompletion(descriptor, index) },
                    onMigrateItem: onMigrateItem,
                    onSkipItem: onSkipItem,
                    onDeleteItem: onDeleteItem
                )
            }

            if hiddenCount > 0 && !isExpanded {
                Button("+\(hiddenCount) more", action: onExpand)
                    .buttonStyle(.plain)
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(height: 24)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .frame(width: width, height: height, alignment: .topLeading)
        .contentShape(Rectangle())
        .background(
            isCurrentPeriod
                ? Color.accentColor.opacity(0.055)
                : Color.secondary.opacity(0.025)
        )
        .matrixGridBoundaries()
        .overlay(alignment: .topTrailing) {
            Button(action: onAddItem) {
                Image(systemName: "plus")
                    .font(.caption2.weight(.bold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(.thinMaterial, in: Circle())
            .padding(4)
            .opacity(showsAddButton ? 1 : 0)
            .allowsHitTesting(showsAddButton)
            .accessibilityLabel("Add item")
        }
        .contextMenu {
            Button("Add", action: onAddItem)
        }
#if os(macOS)
        .onHover { isHovering = $0 }
#endif
    }

    private var showsAddButton: Bool {
#if os(macOS)
        isHovering
#else
        true
#endif
    }

    private func laterPeriods(for descriptor: MatrixCellDescriptor) -> [MatrixPeriodSnapshot] {
        guard case let .matrixItem(item) = descriptor.source,
              let currentPeriodID = item.currentPeriodID
        else { return [] }

        return MatrixGridInteractionPolicy.laterPeriods(
            after: currentPeriodID,
            periods: periods
        )
    }
}

private struct MatrixGridCardView: View {
    var descriptor: MatrixCellDescriptor
    var height: CGFloat
    var isPendingCompletion: Bool
    var laterPeriods: [MatrixPeriodSnapshot]
    var onSelectMatrixItem: (MatrixItemSnapshot) -> Void
    var onSelectDeadline: (DeadlineOccurrence) -> Void
    var onToggleCompletion: () -> Void
    var onMigrateItem: (MatrixItemSnapshot, UUID) -> Void
    var onSkipItem: (MatrixItemSnapshot) -> Void
    var onDeleteItem: (MatrixItemSnapshot) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onToggleCompletion) {
                Image(systemName: isPendingCompletion ? "checkmark.square.fill" : "square")
                    .font(.caption)
                    .foregroundStyle(isPendingCompletion ? Color.secondary : cardColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPendingCompletion ? "Mark incomplete" : "Mark complete")

            Button(action: selectCard) {
                HStack(spacing: 5) {
                    Image(systemName: iconName)
                        .font(.caption2)
                    Text(descriptor.title)
                        .font(AppTypography.text(.caption))
                        .lineLimit(1)
                        .strikethrough(isPendingCompletion)
                    if descriptor.isOverdue && !isPendingCompletion {
                        Text("Overdue")
                            .font(AppTypography.text(.caption2, weight: .semibold))
                            .foregroundStyle(.red)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, minHeight: height - 4, maxHeight: height - 4, alignment: .leading)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 6))
        .foregroundStyle(isPendingCompletion ? Color.secondary : cardColor)
        .contextMenu { matrixItemContextMenu }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .center)
    }

    @ViewBuilder
    private var matrixItemContextMenu: some View {
        if !isPendingCompletion, case let .matrixItem(item) = descriptor.source {
            Button("Move to Next Period") {
                guard let nextPeriod = laterPeriods.first else { return }
                onMigrateItem(item, nextPeriod.id)
            }
            .disabled(laterPeriods.isEmpty)

            Menu("Choose Period…") {
                ForEach(laterPeriods) { period in
                    Button(period.title) {
                        onMigrateItem(item, period.id)
                    }
                }
            }
            .disabled(laterPeriods.isEmpty)

            Button("Skip") { onSkipItem(item) }
            Divider()
            Button("Delete…", role: .destructive) { onDeleteItem(item) }
        }
    }

    private func selectCard() {
        switch descriptor.source {
        case let .matrixItem(item): onSelectMatrixItem(item)
        case let .deadline(occurrence): onSelectDeadline(occurrence)
        }
    }

    private var cardBackground: Color {
        isPendingCompletion ? Color.secondary.opacity(0.12) : cardColor.opacity(0.14)
    }

    private var iconName: String {
        switch descriptor.kind {
        case .deadline: "calendar.badge.exclamationmark"
        case .catchUp: "arrow.uturn.forward"
        case .planned: "circle"
        }
    }

    private var cardColor: Color {
        switch descriptor.kind {
        case .deadline: .red
        case .catchUp: .orange
        case .planned: .accentColor
        }
    }
}

private extension View {
    func matrixGridBoundaries() -> some View {
        overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.secondary.opacity(0.18))
                .frame(height: 1)
        }
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.secondary.opacity(0.18))
                .frame(width: 1)
        }
    }
}

#if DEBUG
enum MatrixGridDebugData {
    static let matrixID = UUID(uuidString: "77777777-7777-7777-7777-777777777777")!
    static let categoryIDs = (0..<20).map { _ in UUID() }
    static let rows = (0..<20).map { index in
        MatrixRowSnapshot(
            id: UUID(),
            matrixID: matrixID,
            name: "Row \(index + 1)",
            lifeCategoryID: categoryIDs[index],
            sortOrder: index
        )
    }
    static let periods = (0..<20).map { index in
        let start = Calendar.current.date(
            byAdding: .day,
            value: index * 7,
            to: Calendar.current.startOfDay(for: .now)
        )!
        return MatrixPeriodSnapshot(
            id: UUID(),
            title: "Period \(index + 1)",
            startDate: start,
            endDateExclusive: start.addingTimeInterval(7 * 86_400),
            sortOrder: index
        )
    }

    static let matrix = MatrixConfigurationDraft(
        matrixID: matrixID,
        name: "20×20 Matrix Grid Smoke",
        startDate: periods[0].startDate,
        endDateExclusive: periods[19].endDateExclusive,
        periodGenerationMode: .weekly,
        rows: rows,
        periods: periods
    )

    static let items: [MatrixItemSnapshot] = {
        var result = rows.enumerated().flatMap { rowIndex, row in
            periods.enumerated().map { periodIndex, period in
                MatrixItemSnapshot(
                    id: UUID(),
                    matrixID: matrixID,
                    rowID: row.id,
                    lifeCategoryID: row.lifeCategoryID,
                    currentPeriodID: period.id,
                    originalPeriodID: period.id,
                    placementStartDate: period.startDate,
                    placementEndDateExclusive: period.endDateExclusive,
                    title: "Card \(rowIndex + 1)-\(periodIndex + 1)",
                    note: "",
                    status: .planned,
                    source: .manual,
                    needsPlacementReason: nil,
                    completedAt: nil,
                    sortOrder: 0,
                    createdAt: period.startDate,
                    updatedAt: period.startDate
                )
            }
        }
        for index in 1...5 {
            let row = rows[0]
            let period = periods[0]
            result.append(
            MatrixItemSnapshot(
                id: UUID(),
                matrixID: matrixID,
                rowID: row.id,
                lifeCategoryID: row.lifeCategoryID,
                currentPeriodID: period.id,
                originalPeriodID: period.id,
                placementStartDate: period.startDate,
                placementEndDateExclusive: period.endDateExclusive,
                    title: "Overflow \(index)",
                note: "",
                status: .planned,
                source: .manual,
                needsPlacementReason: nil,
                completedAt: nil,
                    sortOrder: Double(index),
                createdAt: period.startDate,
                updatedAt: period.startDate
            )
            )
        }
        return result
    }()

    static let fourHundredCardDescriptors: [MatrixCellKey: [MatrixCellDescriptor]] = {
        var result: [MatrixCellKey: [MatrixCellDescriptor]] = [:]
        for item in items {
            guard let rowID = item.rowID, let periodID = item.currentPeriodID else { continue }
                let descriptor = MatrixCellDescriptor(
                    id: .matrixItem(item.id),
                    rowID: rowID,
                    periodID: periodID,
                    title: item.title,
                    kind: .planned,
                    sortOrder: 0,
                    date: item.placementStartDate,
                    source: .matrixItem(item)
                )
                result[MatrixCellKey(rowID: rowID, periodID: periodID)] = [descriptor]
        }
        return result
    }()
}
#endif
