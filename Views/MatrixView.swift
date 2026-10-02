import SwiftData
import SwiftUI

struct MatrixView: View {
    @ObservedObject var calendarStore: CalendarStore
    @ObservedObject var matrixStore: MatrixStore
    var onFirstRunCancel: () -> Void = {}
    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var persistedCategories: [PersistedLifeCategory]

    @State private var isShowingEditSheet = false
    @State private var isShowingNeedsPlacement = false
    @State private var focusedRowID: UUID?
    @State private var focusedPeriodID: UUID?
    @State private var selectedMatrixItemTarget: MatrixItemDetailTarget?
    @State private var itemPendingDeletion: MatrixItemSnapshot?
    @State private var interactionErrorMessage: String?
    @State private var pendingCompletions: [MatrixCellDescriptor.ID: PendingMatrixCompletion] = [:]
    @State private var pendingCompletionTasks: [MatrixCellDescriptor.ID: Task<Void, Never>] = [:]
    @State private var projectionClock = Date.now
    @StateObject private var gridProjectionModel = MatrixGridProjectionModel()

    var body: some View {
        let _ = BodyEvaluationCounter.tick("MatrixView")
        Group {
            if let debugGridSmokeView {
                debugGridSmokeView
            } else if matrixStore.matrix != nil {
                matrixContent
            } else if !matrixStore.hasLoaded {
                ProgressView("Loading Matrix…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage = matrixStore.lastRefreshError {
                ContentUnavailableView {
                    Label("Matrix could not be loaded", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") {
                        matrixStore.refresh()
                    }
                }
            } else {
                MatrixSetupView(
                    mode: .firstRun,
                    draft: initialDraft,
                    categories: matrixSetupCategories,
                    onPreview: { _ in MatrixEditImpact() },
                    onSave: { draft in
                        try matrixStore.createMatrix(from: draft)
                    },
                    onCancel: onFirstRunCancel
                )
            }
        }
        .toolbar {
            if matrixStore.matrix != nil {
                ToolbarItemGroup(placement: .primaryAction) {
                    if needsPlacementCount > 0 {
                        Button("Needs Placement · \(needsPlacementCount)") {
                            isShowingNeedsPlacement = true
                        }
                    }

                    Button("Edit") {
                        focusedRowID = nil
                        focusedPeriodID = nil
                        isShowingEditSheet = true
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingEditSheet) {
            if let draft = matrixStore.matrix {
                MatrixSetupView(
                    mode: .edit,
                    draft: draft,
                    categories: matrixSetupCategories,
                    onPreview: { draft in
                        try matrixStore.previewConfigurationChange(draft)
                    },
                    onSave: { draft in
                        let refreshNow = Date.now
                        try matrixStore.applyConfigurationChange(draft, now: refreshNow)
                        matrixStore.refresh(now: refreshNow)
                        isShowingEditSheet = false
                    },
                    onCancel: {
                        isShowingEditSheet = false
                    },
                    onDelete: {
                        try matrixStore.deleteMatrix(id: draft.matrixID)
                        isShowingEditSheet = false
                    },
                    itemCount: matrixStore.items.count,
                    focusedRowID: focusedRowID,
                    focusedPeriodID: focusedPeriodID
                )
                #if os(macOS)
                .frame(
                    width: MatrixSetupLayoutPolicy.sheetWidth,
                    height: MatrixSetupLayoutPolicy.sheetHeight
                )
                #endif
            }
        }
        .sheet(item: $selectedMatrixItemTarget) { target in
            NavigationStack {
                matrixItemDetailView(for: target)
            }
        }
        .sheet(isPresented: $isShowingNeedsPlacement) {
            NavigationStack {
                MatrixNeedsPlacementView(
                    matrixStore: matrixStore,
                    items: unresolvedMatrixItems,
                    unresolvedDeadlines: unresolvedDeadlines,
                    rows: matrixStore.rows,
                    periods: matrixStore.periods,
                    onEditMatrix: openMatrixEditFromNeedsPlacement
                )
            }
        }
        .confirmationDialog(
            "Delete this item?",
            isPresented: Binding(
                get: { itemPendingDeletion != nil },
                set: { if !$0 { itemPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive, action: deletePendingItem)
            Button("Cancel", role: .cancel) { itemPendingDeletion = nil }
        } message: {
            Text("This deletes only this Matrix item and its history. This cannot be undone.")
        }
        .onDisappear(perform: cancelAllPendingCompletionTimers)
        .task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 60_000_000_000)
                } catch {
                    return
                }
                projectionClock = .now
            }
        }
    }

    private var debugGridSmokeView: AnyView? {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["DAYTIMELINE_MATRIX_GRID_SMOKE"] == "1" else {
            return nil
        }
        let revision = MatrixProjectionRevisionKey(
            configurationRevision: 1,
            itemRevision: 1,
            deadlineRevision: calendarStore.deadlineRevision,
            pendingTokens: [],
            conflictState: nil
        )
        let smokeConflict: MatrixConflictState? =
            ProcessInfo.processInfo.environment["DAYTIMELINE_MATRIX_CONFLICT_SMOKE"] == "1"
            ? MatrixConflictState(
                duplicateCategoryIDs: [UUID()],
                overlappingPeriodIDs: [UUID(), UUID()]
            )
            : nil
        return AnyView(
            VStack(alignment: .leading, spacing: 12) {
                Text(MatrixGridDebugData.matrix.name)
                    .font(AppTypography.text(.title2, weight: .semibold))
                if let smokeConflict {
                    matrixConflictBanner(smokeConflict)
                }
                MatrixGridView(
                    calendarStore: calendarStore,
                    projectionModel: gridProjectionModel,
                    rows: MatrixGridDebugData.rows,
                    periods: MatrixGridDebugData.periods
                )
                .task(id: revision) {
                    gridProjectionModel.update(
                        revision: revision,
                        matrix: MatrixGridDebugData.matrix,
                        rows: MatrixGridDebugData.rows,
                        periods: MatrixGridDebugData.periods,
                        items: MatrixGridDebugData.items,
                        changedItemIDs: Set(MatrixGridDebugData.items.map(\.id)),
                        calendarStore: calendarStore,
                        pendingCompletions: [:]
                    )
                }
            }
            .padding(22)
        )
        #else
        return nil
        #endif
    }

    private var matrixContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let matrix = matrixStore.matrix {
                Text(matrix.name)
                    .font(AppTypography.text(.title2, weight: .semibold))
            }

            HStack(spacing: 6) {
                Image(systemName: matrixStore.isRefreshing ? "arrow.triangle.2.circlepath" : "checkmark.icloud")
                Text(matrixStore.isRefreshing ? "Syncing Matrix…" : "Matrix syncs automatically")
            }
            .font(AppTypography.text(.caption))
            .foregroundStyle(.secondary)

            if let errorMessage = matrixStore.lastRefreshError {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.orange)
            }

            if let interactionErrorMessage {
                Label(interactionErrorMessage, systemImage: "exclamationmark.triangle")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.red)
            }

            if let conflict = matrixStore.conflictState, !conflict.isEmpty {
                matrixConflictBanner(conflict)
            }

            if let matrix = matrixStore.matrix {
                // MatrixGridView owns the row/Period onTapGesture(count: 2) edit targets.
                MatrixGridView(
                    calendarStore: calendarStore,
                    projectionModel: gridProjectionModel,
                    rows: matrixStore.rows,
                    periods: matrixStore.periods,
                    pendingCompletions: pendingCompletions,
                    onAddItem: { rowID, periodID in
                        selectedMatrixItemTarget = .create(rowID: rowID, periodID: periodID)
                    },
                    onSelectMatrixItem: openMatrixItem,
                    onToggleCompletion: toggleCompletion,
                    onMigrateItem: migrateItem,
                    onSkipItem: skipItem,
                    onDeleteItem: { itemPendingDeletion = $0 },
                    onEditRow: { rowID in
                        focusedPeriodID = nil
                        focusedRowID = rowID
                        isShowingEditSheet = true
                    },
                    onEditPeriod: { periodID in
                        focusedRowID = nil
                        focusedPeriodID = periodID
                        isShowingEditSheet = true
                    }
                )
                .task(id: projectionRevisionKey) {
                    gridProjectionModel.update(
                        revision: projectionRevisionKey,
                        matrix: matrix,
                        rows: matrixStore.rows,
                        periods: matrixStore.periods,
                        items: matrixStore.items,
                        changedItemIDs: matrixStore.changedItemIDs,
                        calendarStore: calendarStore,
                        pendingCompletions: pendingCompletions
                    )
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var matrixSetupCategories: [MatrixSetupCategory] {
        persistedCategories.map { category in
            let parent = category.parentId.flatMap { parentID in
                persistedCategories.first(where: { $0.id == parentID })
            }
            return MatrixSetupCategory(
                id: category.id,
                name: category.name,
                symbolName: category.symbolName,
                colorName: category.colorName,
                parentID: category.parentId,
                displayName: parent.map { "\($0.name) / \(category.name)" } ?? category.name,
                isArchived: category.isArchived,
                isGroup: category.isGroup,
                sortOrder: category.sortOrder
            )
        }
    }

    @ViewBuilder
    private func matrixConflictBanner(_ conflict: MatrixConflictState) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Label(conflict.summary, systemImage: "exclamationmark.triangle.fill")
                .font(AppTypography.text(.caption))
                .foregroundStyle(conflict.requiresMatrixEdit ? Color.orange : Color.secondary)
            if conflict.requiresMatrixEdit {
                Button("Repair in Edit") {
                    focusedRowID = nil
                    focusedPeriodID = nil
                    isShowingEditSheet = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var initialDraft: MatrixConfigurationDraft {
        let start = Calendar.current.startOfDay(for: .now)
        let end = Calendar.current.date(byAdding: .day, value: 28, to: start) ?? start
        return MatrixConfigurationDraft(
            name: "My Matrix",
            startDate: start,
            endDateExclusive: end,
            periodGenerationMode: .weekly
        )
    }

    private var unresolvedMatrixItems: [MatrixItemSnapshot] {
        matrixStore.items.filter { $0.status == .needsPlacement }
    }

    private var unresolvedDeadlines: [MatrixDeadlineProjection.Unresolved] {
        gridProjectionModel.unresolvedDeadlines
    }

    private var projectionRevisionKey: MatrixProjectionRevisionKey {
        MatrixProjectionRevisionKey(
            configurationRevision: matrixStore.configurationRevision,
            itemRevision: matrixStore.itemRevision,
            deadlineRevision: calendarStore.deadlineRevision,
            clockMinute: Int64(projectionClock.timeIntervalSince1970 / 60),
            pendingTokens: pendingCompletions.values
                .map(\.token)
                .sorted { $0.uuidString < $1.uuidString },
            conflictState: matrixStore.conflictState
        )
    }

    private var needsPlacementCount: Int {
        unresolvedMatrixItems.count + unresolvedDeadlines.count
    }

    private func openMatrixItem(_ item: MatrixItemSnapshot) {
        guard let rowID = item.rowID, let periodID = item.currentPeriodID else { return }
        selectedMatrixItemTarget = .edit(item, rowID: rowID, periodID: periodID)
    }

    @ViewBuilder
    private func matrixItemDetailView(for target: MatrixItemDetailTarget) -> some View {
        let row = matrixStore.rows.first { $0.id == target.rowID }
        let period = matrixStore.periods.first { $0.id == target.periodID }
        MatrixItemDetailView(
            matrixStore: matrixStore,
            target: target,
            rowName: row?.name ?? "Unavailable Row",
            categoryName: row.map { categoryName(for: $0.lifeCategoryID) } ?? "Unavailable Category",
            periodTitle: period?.title ?? "Unavailable Period"
        )
    }

    private func categoryName(for id: UUID) -> String {
        persistedCategories.first(where: { $0.id == id })?.name ?? "Unknown Category"
    }

    private func migrateItem(_ item: MatrixItemSnapshot, to periodID: UUID) {
        do {
            try matrixStore.migrateItem(id: item.id, to: periodID, now: .now)
            interactionErrorMessage = nil
        } catch {
            interactionErrorMessage = error.localizedDescription
        }
    }

    private func skipItem(_ item: MatrixItemSnapshot) {
        do {
            try matrixStore.skipItem(id: item.id, now: .now)
            interactionErrorMessage = nil
        } catch {
            interactionErrorMessage = error.localizedDescription
        }
    }

    private func deletePendingItem() {
        guard let item = itemPendingDeletion else { return }
        itemPendingDeletion = nil
        do {
            try matrixStore.deleteItem(id: item.id)
            interactionErrorMessage = nil
        } catch {
            interactionErrorMessage = error.localizedDescription
        }
    }

    private func toggleCompletion(_ descriptor: MatrixCellDescriptor, originalIndex: Int) {
        if let pending = pendingCompletions[descriptor.id] {
            reverseCompletion(pending)
        } else {
            beginCompletion(descriptor, originalIndex: originalIndex)
        }
    }

    private func beginCompletion(_ card: MatrixCellDescriptor, originalIndex: Int) {
        let id = card.id
        let token = UUID()
        pendingCompletions[id] = PendingMatrixCompletion(
            token: token,
            card: card,
            originalIndex: originalIndex
        )

        do {
            switch card.source {
            case let .matrixItem(item):
                try matrixStore.setItemCompleted(id: item.id, isCompleted: true, now: .now)
            case let .deadline(occurrence):
                calendarStore.toggleDeadlineCompletion(occurrence.displayDeadline)
            }
            interactionErrorMessage = nil
            scheduleRemoval(id: id, token: token, delay: MatrixPresentationPolicy.completedHideDelay)
        } catch {
            pendingCompletions.removeValue(forKey: id)
            interactionErrorMessage = error.localizedDescription
        }
    }

    private func reverseCompletion(_ pending: PendingMatrixCompletion) {
        do {
            switch pending.card.source {
            case let .matrixItem(item):
                try matrixStore.setItemCompleted(
                    id: item.id,
                    isCompleted: false,
                    restoringPriorStatus: item.status,
                    now: .now
                )
            case let .deadline(occurrence):
                calendarStore.toggleDeadlineCompletion(occurrence.displayDeadline)
            }
            cancelPendingCompletion(id: pending.card.id)
            interactionErrorMessage = nil
        } catch {
            interactionErrorMessage = error.localizedDescription
        }
    }

    private func scheduleRemoval(
        id: MatrixCellDescriptor.ID,
        token: UUID,
        delay: TimeInterval
    ) {
        pendingCompletionTasks[id]?.cancel()
        let nanoseconds = UInt64(max(0, delay) * 1_000_000_000)
        pendingCompletionTasks[id] = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: nanoseconds)
            } catch {
                return
            }
            guard pendingCompletions[id]?.token == token else { return }
            pendingCompletions.removeValue(forKey: id)
            pendingCompletionTasks.removeValue(forKey: id)
        }
    }

    private func cancelPendingCompletion(id: MatrixCellDescriptor.ID) {
        pendingCompletionTasks.removeValue(forKey: id)?.cancel()
        pendingCompletions.removeValue(forKey: id)
    }

    private func cancelAllPendingCompletionTimers() {
        for task in pendingCompletionTasks.values {
            task.cancel()
        }
        pendingCompletionTasks.removeAll()
        pendingCompletions.removeAll()
    }

    private func openMatrixEditFromNeedsPlacement() {
        isShowingNeedsPlacement = false
        DispatchQueue.main.async {
            focusedRowID = nil
            focusedPeriodID = nil
            isShowingEditSheet = true
        }
    }
}
