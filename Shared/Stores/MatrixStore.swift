import Combine
import Foundation
import SwiftData

enum MatrixStoreError: LocalizedError, Equatable {
    case emptyTitle
    case matrixMissing
    case rowMissing
    case periodMissing
    case categoryMismatch
    case invalidConfiguration(MatrixConfigurationError)
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyTitle:
            "A title is required."
        case .matrixMissing:
            "The matrix could not be found."
        case .rowMissing:
            "The matrix row could not be found."
        case .periodMissing:
            "The matrix period could not be found."
        case .categoryMismatch:
            "The row category does not match the item category."
        case let .invalidConfiguration(error):
            "The matrix configuration is invalid: \(error)."
        case let .saveFailed(message):
            "The matrix change could not be saved: \(message)"
        }
    }
}

@MainActor
final class MatrixStore: ObservableObject {
    @Published private(set) var matrix: MatrixConfigurationDraft?
    @Published private(set) var periods: [MatrixPeriodSnapshot] = []
    @Published private(set) var rows: [MatrixRowSnapshot] = []
    @Published private(set) var items: [MatrixItemSnapshot] = []
    @Published private(set) var itemsByCell: [UUID: [UUID: [MatrixItemSnapshot]]] = [:]
    @Published private(set) var hasLoaded = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastRefreshError: String?
    @Published private(set) var conflictState: MatrixConflictState?
    @Published private(set) var configurationRevision: UInt64 = 0
    @Published private(set) var itemRevision: UInt64 = 0
    @Published private(set) var changedItemIDs: Set<UUID> = []

    private let modelContext: ModelContext
    private let saveAction: (ModelContext) throws -> Void
    private var activeMatrixID: UUID?

    init(
        modelContext: ModelContext,
        activeMatrixID: UUID? = nil,
        saveAction: @escaping (ModelContext) throws -> Void = { try $0.save() }
    ) {
        self.modelContext = modelContext
        self.saveAction = saveAction
        self.activeMatrixID = activeMatrixID
        reloadSnapshots(reportingRefreshError: true)
        hasLoaded = true
    }

    func refresh(now: Date = .now) {
        isRefreshing = true
        defer {
            isRefreshing = false
            hasLoaded = true
        }

        do {
            let allMatrices = try fetchAll(PersistedMatrix.self)
            guard let canonicalMatrix = canonicalMatrix(from: allMatrices) else {
                publishEmpty()
                lastRefreshError = nil
                return
            }

            let allPeriods = try fetchAll(PersistedMatrixPeriod.self)
            let allRows = try fetchAll(PersistedMatrixRow.self)
            let allItems = try fetchAll(PersistedMatrixItem.self)
            let allTransitions = try fetchAll(PersistedMatrixTransition.self)
            let recovery = consolidateConcurrentMatrices(
                allMatrices,
                canonical: canonicalMatrix,
                periods: allPeriods,
                rows: allRows,
                items: allItems,
                transitions: allTransitions,
                now: now
            )
            activeMatrixID = canonicalMatrix.id

            let activePeriods = allPeriods.filter { $0.matrixId == canonicalMatrix.id }
            let activeRows = allRows.filter { $0.matrixId == canonicalMatrix.id }
            let activeItems = allItems.filter { $0.matrixId == canonicalMatrix.id }
            let activeTransitions = allTransitions.filter { $0.matrixId == canonicalMatrix.id }
            let deduplicated = deduplicateTransitions(activeTransitions)
            for duplicate in deduplicated.duplicates {
                modelContext.delete(duplicate)
            }

            let placementRepair = repairStaleImportedPlacements(
                items: activeItems,
                rows: activeRows,
                periods: activePeriods,
                matrixID: canonicalMatrix.id,
                now: now
            )
            let conflict = conflictSnapshot(
                rows: activeRows,
                periods: activePeriods,
                items: activeItems,
                recoveredConcurrentMatrixCount: recovery.recoveredCount,
                staleItemIDs: placementRepair.repairedItemIDs
            )

            var needsSave = recovery.changed
                || !deduplicated.duplicates.isEmpty
                || placementRepair.didChange
            if !conflict.requiresMatrixEdit {
                needsSave = reconcile(
                    items: activeItems,
                    periods: activePeriods,
                    transitions: deduplicated.retained
                ) || needsSave
            }

            let periodSnapshots = activePeriods.map(periodSnapshot)
            let itemSnapshots = activeItems.map(itemSnapshot)
            let existingKeys = Set(
                deduplicated.retained.lazy
                    .map(\.idempotencyKey)
                    .filter { !$0.isEmpty }
            )
            let commands = conflict.requiresMatrixEdit
                ? []
                : MatrixRolloverPolicy.commands(
                    items: itemSnapshots,
                    periods: periodSnapshots,
                    existingIdempotencyKeys: existingKeys,
                    now: now
                )

            for command in commands {
                guard let item = activeItems.first(where: { $0.id == command.itemID }) else {
                    continue
                }
                switch command {
                case let .rollover(_, sourcePeriodID, targetPeriodID, resultingStatus, key):
                    guard let target = activePeriods.first(where: { $0.id == targetPeriodID }) else {
                        continue
                    }
                    item.currentPeriodId = targetPeriodID
                    item.placementStartDate = target.startDate
                    item.placementEndDateExclusive = target.endDateExclusive
                    item.status = resultingStatus
                    item.needsPlacementReason = nil
                    item.completedAt = nil
                    item.updatedAt = now
                    let transition = PersistedMatrixTransition(
                        matrixId: canonicalMatrix.id,
                        itemId: item.id,
                        fromPeriodId: sourcePeriodID,
                        toPeriodId: targetPeriodID,
                        reason: .automaticCatchUp,
                        resultingStatus: resultingStatus,
                        idempotencyKey: key,
                        occurredAt: now
                    )
                    modelContext.insert(transition)
                    needsSave = true
                case let .needsPlacement(_, reason):
                    let fromPeriodID = item.currentPeriodId
                    item.currentPeriodId = nil
                    item.status = .needsPlacement
                    item.needsPlacementReason = reason
                    item.completedAt = nil
                    item.updatedAt = now
                    let transition = PersistedMatrixTransition(
                        matrixId: canonicalMatrix.id,
                        itemId: item.id,
                        fromPeriodId: fromPeriodID,
                        toPeriodId: nil,
                        reason: .structuralRemap,
                        resultingStatus: .needsPlacement,
                        occurredAt: now
                    )
                    modelContext.insert(transition)
                    needsSave = true
                }
            }

            if needsSave {
                do {
                    try saveAction(modelContext)
                } catch {
                    modelContext.rollback()
                    lastRefreshError = error.localizedDescription
                    return
                }
            }
            reloadSnapshots(reportingRefreshError: true, conflictOverride: conflict)
        } catch {
            modelContext.rollback()
            lastRefreshError = error.localizedDescription
        }
    }

    func createMatrix(from draft: MatrixConfigurationDraft, now: Date = .now) throws {
        let resolved = try validatedConfiguration(draft)
        let existing = try fetchAll(PersistedMatrix.self)
        guard !existing.contains(where: { $0.id == draft.matrixID }) else {
            throw MatrixStoreError.invalidConfiguration(.duplicateCategoryBinding)
        }

        try performMutation(publishing: draft.matrixID) {
            modelContext.insert(PersistedMatrix(
                id: draft.matrixID,
                name: trimmed(draft.name),
                startDate: resolved.startDate,
                endDateExclusive: resolved.endDateExclusive,
                periodGenerationMode: draft.periodGenerationMode,
                createdAt: now,
                updatedAt: now
            ))
            for period in resolved.periods {
                modelContext.insert(PersistedMatrixPeriod(
                    id: period.id,
                    matrixId: draft.matrixID,
                    title: period.title,
                    startDate: period.startDate,
                    endDateExclusive: period.endDateExclusive,
                    sortOrder: period.sortOrder,
                    createdAt: now,
                    updatedAt: now
                ))
            }
            for row in resolved.rows {
                modelContext.insert(PersistedMatrixRow(
                    id: row.id,
                    matrixId: draft.matrixID,
                    name: row.name,
                    lifeCategoryId: row.lifeCategoryID,
                    sortOrder: row.sortOrder,
                    createdAt: now,
                    updatedAt: now
                ))
            }
        }
    }

    func previewConfigurationChange(
        _ draft: MatrixConfigurationDraft
    ) throws -> MatrixEditImpact {
        let resolved = try validatedConfiguration(draft)
        _ = try requireMatrix(id: draft.matrixID)
        let existingPeriods = try fetchAll(PersistedMatrixPeriod.self)
            .filter { $0.matrixId == draft.matrixID }
        let persistedItems = try fetchAll(PersistedMatrixItem.self)
            .filter { $0.matrixId == draft.matrixID }
        return editImpact(
            items: persistedItems,
            existingPeriods: existingPeriods,
            proposedRows: resolved.rows,
            proposedPeriods: resolved.periods
        )
    }

    func applyConfigurationChange(
        _ draft: MatrixConfigurationDraft,
        now: Date = .now
    ) throws {
        let resolved = try validatedConfiguration(draft)
        let persistedMatrix = try requireMatrix(id: draft.matrixID)
        let existingPeriods = try fetchAll(PersistedMatrixPeriod.self)
            .filter { $0.matrixId == draft.matrixID }
        let existingRows = try fetchAll(PersistedMatrixRow.self)
            .filter { $0.matrixId == draft.matrixID }
        let persistedItems = try fetchAll(PersistedMatrixItem.self)
            .filter { $0.matrixId == draft.matrixID }
        let remaps = configurationRemaps(
            items: persistedItems,
            existingPeriods: existingPeriods,
            proposedRows: resolved.rows,
            proposedPeriods: resolved.periods
        )

        try performMutation(publishing: draft.matrixID) {
            persistedMatrix.name = trimmed(draft.name)
            persistedMatrix.startDate = resolved.startDate
            persistedMatrix.endDateExclusive = resolved.endDateExclusive
            persistedMatrix.periodGenerationMode = draft.periodGenerationMode
            persistedMatrix.updatedAt = now

            let existingPeriodsByID = existingPeriods.reduce(
                into: [UUID: PersistedMatrixPeriod]()
            ) { result, period in
                result[period.id] = result[period.id] ?? period
            }
            let proposedPeriodIDs = Set(resolved.periods.map(\.id))
            for period in resolved.periods {
                if let persisted = existingPeriodsByID[period.id] {
                    persisted.title = period.title
                    persisted.startDate = period.startDate
                    persisted.endDateExclusive = period.endDateExclusive
                    persisted.sortOrder = period.sortOrder
                    persisted.updatedAt = now
                } else {
                    modelContext.insert(PersistedMatrixPeriod(
                        id: period.id,
                        matrixId: draft.matrixID,
                        title: period.title,
                        startDate: period.startDate,
                        endDateExclusive: period.endDateExclusive,
                        sortOrder: period.sortOrder,
                        createdAt: now,
                        updatedAt: now
                    ))
                }
            }

            let existingRowsByID = existingRows.reduce(
                into: [UUID: PersistedMatrixRow]()
            ) { result, row in
                result[row.id] = result[row.id] ?? row
            }
            let proposedRowIDs = Set(resolved.rows.map(\.id))
            for row in resolved.rows {
                if let persisted = existingRowsByID[row.id] {
                    persisted.name = row.name
                    persisted.lifeCategoryId = row.lifeCategoryID
                    persisted.sortOrder = row.sortOrder
                    persisted.updatedAt = now
                } else {
                    modelContext.insert(PersistedMatrixRow(
                        id: row.id,
                        matrixId: draft.matrixID,
                        name: row.name,
                        lifeCategoryId: row.lifeCategoryID,
                        sortOrder: row.sortOrder,
                        createdAt: now,
                        updatedAt: now
                    ))
                }
            }

            for remap in remaps where remap.hasChange {
                let item = remap.item
                item.rowId = remap.rowID
                item.currentPeriodId = remap.period?.id
                item.placementStartDate = remap.period?.startDate
                item.placementEndDateExclusive = remap.period?.endDateExclusive
                item.status = remap.status
                item.needsPlacementReason = remap.needsPlacementReason
                if remap.status != .completed {
                    item.completedAt = nil
                }
                item.updatedAt = now
                modelContext.insert(PersistedMatrixTransition(
                    matrixId: draft.matrixID,
                    itemId: item.id,
                    fromPeriodId: remap.fromPeriodID,
                    toPeriodId: remap.period?.id,
                    reason: .structuralRemap,
                    resultingStatus: remap.status,
                    occurredAt: now
                ))
            }

            for period in existingPeriods where !proposedPeriodIDs.contains(period.id) {
                modelContext.delete(period)
            }
            for row in existingRows {
                let isCanonicalExistingRow = existingRowsByID[row.id] === row
                if !proposedRowIDs.contains(row.id) || !isCanonicalExistingRow {
                    modelContext.delete(row)
                }
            }
        }
    }

    func createItem(
        title: String,
        note: String,
        rowID: UUID,
        periodID: UUID,
        now: Date = .now
    ) throws {
        let cleanTitle = trimmed(title)
        guard !cleanTitle.isEmpty else {
            throw MatrixStoreError.emptyTitle
        }
        let row = try requireRow(id: rowID)
        let period = try requirePeriod(id: periodID)
        guard row.matrixId == period.matrixId else {
            throw MatrixStoreError.categoryMismatch
        }
        _ = try requireMatrix(id: row.matrixId)
        let nextSortOrder = try fetchAll(PersistedMatrixItem.self)
            .filter { $0.matrixId == row.matrixId && $0.rowId == rowID && $0.currentPeriodId == periodID }
            .map(\.sortOrder)
            .max()
            .map { $0 + 1 } ?? 0
        let itemID = UUID()

        try performMutation(publishing: row.matrixId) {
            modelContext.insert(PersistedMatrixItem(
                id: itemID,
                matrixId: row.matrixId,
                rowId: row.id,
                lifeCategoryId: row.lifeCategoryId,
                currentPeriodId: period.id,
                originalPeriodId: period.id,
                placementStartDate: period.startDate,
                placementEndDateExclusive: period.endDateExclusive,
                title: cleanTitle,
                note: note,
                status: .planned,
                source: .manual,
                sortOrder: nextSortOrder,
                createdAt: now,
                updatedAt: now
            ))
            modelContext.insert(PersistedMatrixTransition(
                matrixId: row.matrixId,
                itemId: itemID,
                fromPeriodId: nil,
                toPeriodId: period.id,
                reason: .created,
                resultingStatus: .planned,
                occurredAt: now
            ))
        }
    }

    func updateItem(
        id: UUID,
        title: String,
        note: String,
        now: Date = .now
    ) throws {
        let cleanTitle = trimmed(title)
        guard !cleanTitle.isEmpty else {
            throw MatrixStoreError.emptyTitle
        }
        let item = try requireItem(id: id)
        try performMutation(publishing: item.matrixId) {
            item.title = cleanTitle
            item.note = note
            item.updatedAt = now
        }
    }

    func migrateItem(id: UUID, to periodID: UUID, now: Date = .now) throws {
        let item = try requireItem(id: id)
        let period = try requirePeriod(id: periodID)
        guard item.matrixId == period.matrixId else {
            throw MatrixStoreError.periodMissing
        }
        let fromPeriodID = item.currentPeriodId
        let resultingStatus: MatrixItemStatus =
            item.status == .catchUp || item.status == .needsPlacement ? .planned : item.status
        let placementIsUnchanged = item.currentPeriodId == period.id
            && item.placementStartDate == period.startDate
            && item.placementEndDateExclusive == period.endDateExclusive
            && item.status == resultingStatus
            && item.needsPlacementReason == nil
        if placementIsUnchanged {
            activeMatrixID = item.matrixId
            reloadSnapshots()
            return
        }

        try performMutation(publishing: item.matrixId) {
            item.currentPeriodId = period.id
            item.placementStartDate = period.startDate
            item.placementEndDateExclusive = period.endDateExclusive
            item.status = resultingStatus
            item.needsPlacementReason = nil
            if resultingStatus != .completed {
                item.completedAt = nil
            }
            item.updatedAt = now
            modelContext.insert(PersistedMatrixTransition(
                matrixId: item.matrixId,
                itemId: item.id,
                fromPeriodId: fromPeriodID,
                toPeriodId: period.id,
                reason: .manualMigration,
                resultingStatus: resultingStatus,
                occurredAt: now
            ))
        }
    }

    func skipItem(id: UUID, now: Date = .now) throws {
        let item = try requireItem(id: id)
        if item.status == .skipped {
            activeMatrixID = item.matrixId
            reloadSnapshots()
            return
        }
        try performMutation(publishing: item.matrixId) {
            item.status = .skipped
            item.needsPlacementReason = nil
            item.completedAt = nil
            item.updatedAt = now
            appendStateTransition(for: item, reason: .skipped, now: now)
        }
    }

    func setItemCompleted(
        id: UUID,
        isCompleted: Bool,
        restoringPriorStatus: MatrixItemStatus? = nil,
        now: Date = .now
    ) throws {
        let item = try requireItem(id: id)
        if !isCompleted, item.status != .completed {
            activeMatrixID = item.matrixId
            reloadSnapshots()
            return
        }
        let status: MatrixItemStatus
        if isCompleted {
            status = .completed
        } else {
            status = restoringPriorStatus == .catchUp ? .catchUp : .planned
        }
        let reason: MatrixTransitionReason = isCompleted ? .completed : .reopened
        if item.status == status,
           (isCompleted ? item.completedAt != nil : item.completedAt == nil) {
            activeMatrixID = item.matrixId
            reloadSnapshots()
            return
        }
        try performMutation(publishing: item.matrixId) {
            item.status = status
            item.needsPlacementReason = nil
            item.completedAt = isCompleted ? now : nil
            item.updatedAt = now
            appendStateTransition(for: item, reason: reason, now: now)
        }
    }

    func placeItem(
        id: UUID,
        rowID: UUID,
        periodID: UUID,
        now: Date = .now
    ) throws {
        let item = try requireItem(id: id)
        let row = try requireRow(id: rowID)
        let period = try requirePeriod(id: periodID)
        guard item.matrixId == row.matrixId, item.matrixId == period.matrixId else {
            throw MatrixStoreError.matrixMissing
        }
        guard item.lifeCategoryId == row.lifeCategoryId else {
            throw MatrixStoreError.categoryMismatch
        }
        let fromPeriodID = item.currentPeriodId
        let resultingStatus: MatrixItemStatus =
            item.status == .needsPlacement || item.status == .catchUp ? .planned : item.status
        let placementIsUnchanged = item.rowId == row.id
            && item.currentPeriodId == period.id
            && item.placementStartDate == period.startDate
            && item.placementEndDateExclusive == period.endDateExclusive
            && item.status == resultingStatus
            && item.needsPlacementReason == nil
        if placementIsUnchanged {
            activeMatrixID = item.matrixId
            reloadSnapshots()
            return
        }
        try performMutation(publishing: item.matrixId) {
            item.rowId = row.id
            item.currentPeriodId = period.id
            item.placementStartDate = period.startDate
            item.placementEndDateExclusive = period.endDateExclusive
            item.status = resultingStatus
            item.needsPlacementReason = nil
            if resultingStatus != .completed {
                item.completedAt = nil
            }
            item.updatedAt = now
            modelContext.insert(PersistedMatrixTransition(
                matrixId: item.matrixId,
                itemId: item.id,
                fromPeriodId: fromPeriodID,
                toPeriodId: period.id,
                reason: .manuallyPlaced,
                resultingStatus: resultingStatus,
                occurredAt: now
            ))
        }
    }

    func deleteItem(id: UUID) throws {
        let item = try requireItem(id: id)
        let matrixID = item.matrixId
        let transitions = try fetchAll(PersistedMatrixTransition.self)
            .filter { $0.itemId == id }
        try performMutation(publishing: matrixID) {
            for transition in transitions {
                modelContext.delete(transition)
            }
            modelContext.delete(item)
        }
    }

    func deleteMatrix(id: UUID) throws {
        let matrix = try requireMatrix(id: id)
        let periods = try fetchAll(PersistedMatrixPeriod.self).filter { $0.matrixId == id }
        let rows = try fetchAll(PersistedMatrixRow.self).filter { $0.matrixId == id }
        let items = try fetchAll(PersistedMatrixItem.self).filter { $0.matrixId == id }
        let transitions = try fetchAll(PersistedMatrixTransition.self).filter { $0.matrixId == id }
        try performMutation(publishing: id) {
            for transition in transitions {
                modelContext.delete(transition)
            }
            for item in items {
                modelContext.delete(item)
            }
            for row in rows {
                modelContext.delete(row)
            }
            for period in periods {
                modelContext.delete(period)
            }
            modelContext.delete(matrix)
        }
    }

    private struct ResolvedConfiguration {
        let rows: [MatrixRowSnapshot]
        let periods: [MatrixPeriodSnapshot]
        let startDate: Date
        let endDateExclusive: Date
    }

    private struct ItemRemap {
        let item: PersistedMatrixItem
        let fromPeriodID: UUID?
        let rowID: UUID?
        let period: MatrixPeriodSnapshot?
        let status: MatrixItemStatus
        let needsPlacementReason: MatrixNeedsPlacementReason?
        let hasChange: Bool
    }

    private func validatedConfiguration(
        _ draft: MatrixConfigurationDraft
    ) throws -> ResolvedConfiguration {
        guard !trimmed(draft.name).isEmpty else {
            throw MatrixStoreError.emptyTitle
        }
        guard draft.endDateExclusive > draft.startDate else {
            throw MatrixStoreError.invalidConfiguration(.invalidDateRange)
        }
        guard draft.rows.allSatisfy({ $0.matrixID == draft.matrixID }) else {
            throw MatrixStoreError.categoryMismatch
        }
        guard draft.rows.allSatisfy({ !trimmed($0.name).isEmpty }) else {
            throw MatrixStoreError.emptyTitle
        }
        guard Set(draft.rows.map(\.id)).count == draft.rows.count else {
            throw MatrixStoreError.invalidConfiguration(.duplicateCategoryBinding)
        }

        do {
            let resolvedPeriods: [MatrixPeriodSnapshot]
            let allowedStart: Date
            let allowedEndExclusive: Date
            switch draft.periodGenerationMode {
            case .weekly, .fixedDays:
                let calendar = Calendar.current
                let generatedPeriods = try MatrixPeriodPolicy.generate(
                    start: draft.startDate,
                    endExclusive: draft.endDateExclusive,
                    mode: draft.periodGenerationMode,
                    calendar: calendar
                )
                resolvedPeriods = MatrixPeriodPolicy.stabilizedGeneratedPeriods(
                    generatedPeriods,
                    using: draft.periods
                )
                allowedStart = calendar.startOfDay(for: draft.startDate)
                allowedEndExclusive = calendar.startOfDay(for: draft.endDateExclusive)
            case .custom:
                resolvedPeriods = draft.periods
                allowedStart = draft.startDate
                allowedEndExclusive = draft.endDateExclusive
            }
            try MatrixPeriodPolicy.validate(resolvedPeriods)
            guard resolvedPeriods.allSatisfy({ !trimmed($0.title).isEmpty }) else {
                throw MatrixStoreError.emptyTitle
            }
            guard Set(resolvedPeriods.map(\.id)).count == resolvedPeriods.count,
                  resolvedPeriods.allSatisfy({ period in
                      allowedStart <= period.startDate
                          && period.endDateExclusive <= allowedEndExclusive
                  }) else {
                throw MatrixConfigurationError.invalidDateRange
            }
            return ResolvedConfiguration(
                rows: draft.rows,
                periods: resolvedPeriods,
                startDate: allowedStart,
                endDateExclusive: allowedEndExclusive
            )
        } catch let error as MatrixConfigurationError {
            throw MatrixStoreError.invalidConfiguration(error)
        }
    }

    private func editImpact(
        items: [PersistedMatrixItem],
        existingPeriods: [PersistedMatrixPeriod],
        proposedRows: [MatrixRowSnapshot],
        proposedPeriods: [MatrixPeriodSnapshot]
    ) -> MatrixEditImpact {
        let remaps = configurationRemaps(
            items: items,
            existingPeriods: existingPeriods,
            proposedRows: proposedRows,
            proposedPeriods: proposedPeriods
        )
        return MatrixEditImpact(
            movedItemCount: remaps.filter {
                guard $0.hasChange,
                      let destinationRowID = $0.rowID,
                      let destinationPeriodID = $0.period?.id else {
                    return false
                }
                return $0.item.rowId != destinationRowID
                    || $0.fromPeriodID != destinationPeriodID
            }.count,
            needsPlacementItemCount: remaps.filter {
                $0.hasChange
                    && $0.item.status != .needsPlacement
                    && $0.status == .needsPlacement
            }.count
        )
    }

    private func configurationRemaps(
        items: [PersistedMatrixItem],
        existingPeriods: [PersistedMatrixPeriod],
        proposedRows: [MatrixRowSnapshot],
        proposedPeriods: [MatrixPeriodSnapshot]
    ) -> [ItemRemap] {
        let oldPeriodsByID = existingPeriods.reduce(
            into: [UUID: PersistedMatrixPeriod]()
        ) { result, period in
            result[period.id] = result[period.id] ?? period
        }

        return items.map { item in
            let destinationRow = MatrixPlacementPolicy.destinationRow(
                previousRowID: item.rowId,
                categoryID: item.lifeCategoryId,
                candidates: proposedRows
            )

            let previousStart = item.placementStartDate
                ?? item.currentPeriodId.flatMap { oldPeriodsByID[$0]?.startDate }
            let previousEndExclusive = item.placementEndDateExclusive
                ?? item.currentPeriodId.flatMap { oldPeriodsByID[$0]?.endDateExclusive }
            let destinationPeriod: MatrixPeriodSnapshot?
            if let previousStart,
               let previousEndExclusive,
               previousStart < previousEndExclusive {
                destinationPeriod = MatrixPlacementPolicy.destinationPeriod(
                    previousPeriodID: item.currentPeriodId,
                    previousRange: DateInterval(
                        start: previousStart,
                        end: previousEndExclusive
                    ),
                    candidates: proposedPeriods
                )
            } else {
                destinationPeriod = nil
            }

            let unresolvedPlacementReason: MatrixNeedsPlacementReason?
            if destinationRow == nil {
                unresolvedPlacementReason = .missingRow
            } else if destinationPeriod == nil {
                unresolvedPlacementReason = .noOverlappingPeriod
            } else {
                unresolvedPlacementReason = nil
            }

            let resultingStatus: MatrixItemStatus
            let placementReason: MatrixNeedsPlacementReason?
            if item.status == .completed || item.status == .skipped {
                resultingStatus = item.status
                placementReason = nil
            } else if unresolvedPlacementReason != nil {
                resultingStatus = .needsPlacement
                placementReason = unresolvedPlacementReason
            } else if item.status == .needsPlacement {
                resultingStatus = .planned
                placementReason = nil
            } else {
                resultingStatus = item.status
                placementReason = nil
            }

            let rangeChanged = item.placementStartDate != destinationPeriod?.startDate
                || item.placementEndDateExclusive != destinationPeriod?.endDateExclusive
            let hasChange = item.rowId != destinationRow?.id
                || item.currentPeriodId != destinationPeriod?.id
                || rangeChanged
                || item.status != resultingStatus
                || item.needsPlacementReason != placementReason
            return ItemRemap(
                item: item,
                fromPeriodID: item.currentPeriodId,
                rowID: destinationRow?.id,
                period: destinationPeriod,
                status: resultingStatus,
                needsPlacementReason: placementReason,
                hasChange: hasChange
            )
        }
    }

    private func reconcile(
        items: [PersistedMatrixItem],
        periods: [PersistedMatrixPeriod],
        transitions: [PersistedMatrixTransition]
    ) -> Bool {
        let transitionsByItem = Dictionary(grouping: transitions, by: \.itemId)
        let periodsByID = periods.reduce(into: [UUID: PersistedMatrixPeriod]()) { result, period in
            result[period.id] = result[period.id] ?? period
        }
        var changed = false
        for item in items {
            guard let history = transitionsByItem[item.id],
                  let stateTransition = effectiveTransition(in: history) else {
                continue
            }

            let materializedUpdatedAt = item.updatedAt
            let latestTerminal = history
                .filter { $0.reason == .completed || $0.reason == .skipped }
                .max(by: transitionComesBefore)
            let terminalBarrier = latestTerminal.map { terminal in
                terminal.reason == .skipped || !history.contains {
                    $0.reason == .reopened && transitionComesBefore(terminal, $0)
                }
            } ?? false

            // Status is governed by the terminal/reopen timeline. Placement is
            // deliberately handled below: completed and skipped items may still be
            // legally migrated or structurally remapped without losing terminal state.
            var desiredStatus = item.status
            var desiredCompletedAt = item.completedAt
            var desiredPlacementReason = item.needsPlacementReason
            let shouldApplyState = latestTerminal != nil
                || stateTransition.occurredAt > materializedUpdatedAt
            if shouldApplyState {
                switch stateTransition.reason {
                case .completed:
                    desiredStatus = .completed
                    desiredCompletedAt = stateTransition.occurredAt
                    desiredPlacementReason = nil
                case .skipped:
                    desiredStatus = .skipped
                    desiredCompletedAt = nil
                    desiredPlacementReason = nil
                case .reopened:
                    desiredStatus = stateTransition.resultingStatus == .catchUp
                        ? .catchUp
                        : .planned
                    desiredCompletedAt = nil
                    desiredPlacementReason = nil
                default:
                    desiredStatus = stateTransition.resultingStatus
                    desiredCompletedAt = desiredStatus == .completed
                        ? stateTransition.occurredAt
                        : nil
                    if desiredStatus == .needsPlacement {
                        desiredPlacementReason = item.needsPlacementReason ?? .missingRow
                    } else {
                        desiredPlacementReason = nil
                    }
                }
            }

            var desiredPeriodID = item.currentPeriodId
            var desiredStart = item.placementStartDate
            var desiredEndExclusive = item.placementEndDateExclusive
            let placementTransition = latestPlacementTransition(
                in: history,
                terminalBarrier: terminalBarrier,
                latestTerminal: latestTerminal
            )
            if let placementTransition,
               placementTransition.occurredAt > materializedUpdatedAt
                    || (latestTerminal != nil && !terminalBarrier) {
                let destinationPeriod = placementTransition.toPeriodId.flatMap { periodsByID[$0] }
                desiredPeriodID = destinationPeriod?.id
                desiredStart = destinationPeriod?.startDate
                desiredEndExclusive = destinationPeriod?.endDateExclusive
                if destinationPeriod == nil,
                   desiredStatus != .completed,
                   desiredStatus != .skipped {
                    desiredStatus = .needsPlacement
                    desiredCompletedAt = nil
                    desiredPlacementReason = .missingPeriod
                }
            }

            if item.status != desiredStatus
                || item.completedAt != desiredCompletedAt
                || item.needsPlacementReason != desiredPlacementReason
                || item.currentPeriodId != desiredPeriodID
                || item.placementStartDate != desiredStart
                || item.placementEndDateExclusive != desiredEndExclusive {
                item.status = desiredStatus
                item.completedAt = desiredCompletedAt
                item.needsPlacementReason = desiredPlacementReason
                item.currentPeriodId = desiredPeriodID
                item.placementStartDate = desiredStart
                item.placementEndDateExclusive = desiredEndExclusive
                changed = true
            }
            let latestAppliedAt = [
                shouldApplyState ? stateTransition.occurredAt : nil,
                placementTransition?.occurredAt,
            ].compactMap { $0 }.max()
            if let latestAppliedAt, latestAppliedAt > item.updatedAt {
                item.updatedAt = latestAppliedAt
                changed = true
            }
        }
        return changed
    }

    private func deduplicateTransitions(
        _ transitions: [PersistedMatrixTransition]
    ) -> (
        retained: [PersistedMatrixTransition],
        duplicates: [PersistedMatrixTransition]
    ) {
        var retainedWithoutKey: [PersistedMatrixTransition] = []
        var retainedByKey: [String: PersistedMatrixTransition] = [:]
        var duplicates: [PersistedMatrixTransition] = []

        for transition in transitions.sorted(by: transitionComesBefore) {
            guard !transition.idempotencyKey.isEmpty else {
                retainedWithoutKey.append(transition)
                continue
            }
            if let previous = retainedByKey.updateValue(
                transition,
                forKey: transition.idempotencyKey
            ) {
                duplicates.append(previous)
            }
        }

        return (
            retained: retainedWithoutKey + retainedByKey.values,
            duplicates: duplicates
        )
    }

    private func latestPlacementTransition(
        in history: [PersistedMatrixTransition],
        terminalBarrier: Bool,
        latestTerminal: PersistedMatrixTransition?
    ) -> PersistedMatrixTransition? {
        history
            .filter { transition in
                guard isPlacementChanging(transition.reason) else {
                    return false
                }
                guard !isAutomaticDuringTerminalInterval(transition, in: history) else {
                    return false
                }
                guard terminalBarrier,
                      let latestTerminal,
                      transitionComesBefore(latestTerminal, transition) else {
                    return true
                }
                return isTerminalCompatiblePlacementEdit(transition.reason)
            }
            .max(by: transitionComesBefore)
    }

    private func isAutomaticDuringTerminalInterval(
        _ transition: PersistedMatrixTransition,
        in history: [PersistedMatrixTransition]
    ) -> Bool {
        guard transition.reason == .automaticCatchUp else {
            return false
        }
        return history.contains { terminal in
            guard terminal.reason == .completed || terminal.reason == .skipped,
                  transitionComesBefore(terminal, transition) else {
                return false
            }
            return terminal.reason == .skipped || !history.contains { reopened in
                reopened.reason == .reopened
                    && transitionComesBefore(terminal, reopened)
                    && transitionComesBefore(reopened, transition)
            }
        }
    }

    private func isPlacementChanging(_ reason: MatrixTransitionReason) -> Bool {
        switch reason {
        case .created, .automaticCatchUp, .manualMigration, .structuralRemap, .manuallyPlaced:
            true
        case .completed, .reopened, .skipped:
            false
        }
    }

    private func isTerminalCompatiblePlacementEdit(_ reason: MatrixTransitionReason) -> Bool {
        switch reason {
        case .manualMigration, .structuralRemap, .manuallyPlaced:
            true
        case .created, .automaticCatchUp, .completed, .reopened, .skipped:
            false
        }
    }

    private func effectiveTransition(
        in history: [PersistedMatrixTransition]
    ) -> PersistedMatrixTransition? {
        guard let latest = history.max(by: transitionComesBefore) else {
            return nil
        }
        guard let latestTerminal = history
            .filter({ $0.reason == .completed || $0.reason == .skipped })
            .max(by: transitionComesBefore) else {
            return latest
        }
        guard latestTerminal.reason == .completed else {
            return latestTerminal
        }
        let hasLaterReopened = history.contains {
            $0.reason == .reopened && transitionComesBefore(latestTerminal, $0)
        }
        return hasLaterReopened ? latest : latestTerminal
    }

    private func appendStateTransition(
        for item: PersistedMatrixItem,
        reason: MatrixTransitionReason,
        now: Date
    ) {
        modelContext.insert(PersistedMatrixTransition(
            matrixId: item.matrixId,
            itemId: item.id,
            fromPeriodId: item.currentPeriodId,
            toPeriodId: item.currentPeriodId,
            reason: reason,
            resultingStatus: item.status,
            occurredAt: now
        ))
    }

    private func performMutation(
        publishing matrixID: UUID,
        _ mutation: () throws -> Void
    ) throws {
        try mutation()
        do {
            try saveAction(modelContext)
        } catch {
            modelContext.rollback()
            reloadSnapshots()
            throw MatrixStoreError.saveFailed(error.localizedDescription)
        }
        activeMatrixID = matrixID
        reloadSnapshots()
    }

    private func requireMatrix(id: UUID) throws -> PersistedMatrix {
        guard let matrix = try fetchAll(PersistedMatrix.self).first(where: { $0.id == id }) else {
            throw MatrixStoreError.matrixMissing
        }
        return matrix
    }

    private func requireRow(id: UUID) throws -> PersistedMatrixRow {
        guard let row = try fetchAll(PersistedMatrixRow.self).first(where: { $0.id == id }) else {
            throw MatrixStoreError.rowMissing
        }
        return row
    }

    private func requirePeriod(id: UUID) throws -> PersistedMatrixPeriod {
        guard let period = try fetchAll(PersistedMatrixPeriod.self).first(where: { $0.id == id }) else {
            throw MatrixStoreError.periodMissing
        }
        return period
    }

    private func requireItem(id: UUID) throws -> PersistedMatrixItem {
        guard let item = try fetchAll(PersistedMatrixItem.self).first(where: { $0.id == id }) else {
            throw MatrixStoreError.matrixMissing
        }
        return item
    }

    private func fetchAll<T: PersistentModel>(_ type: T.Type) throws -> [T] {
        try modelContext.fetch(FetchDescriptor<T>())
    }

    private func canonicalMatrix(from matrices: [PersistedMatrix]) -> PersistedMatrix? {
        matrices.sorted {
            if $0.createdAt != $1.createdAt {
                return $0.createdAt < $1.createdAt
            }
            return $0.id.uuidString < $1.id.uuidString
        }.first
    }

    private func consolidateConcurrentMatrices(
        _ matrices: [PersistedMatrix],
        canonical: PersistedMatrix,
        periods: [PersistedMatrixPeriod],
        rows: [PersistedMatrixRow],
        items: [PersistedMatrixItem],
        transitions: [PersistedMatrixTransition],
        now: Date
    ) -> (recoveredCount: Int, changed: Bool) {
        let extraMatrixIDs = Set(matrices.lazy.map(\.id).filter { $0 != canonical.id })
        guard !extraMatrixIDs.isEmpty else {
            return (0, false)
        }

        for period in periods where extraMatrixIDs.contains(period.matrixId) {
            period.matrixId = canonical.id
        }
        for row in rows where extraMatrixIDs.contains(row.matrixId) {
            row.matrixId = canonical.id
        }
        for item in items where extraMatrixIDs.contains(item.matrixId) {
            item.matrixId = canonical.id
        }
        for transition in transitions where extraMatrixIDs.contains(transition.matrixId) {
            transition.matrixId = canonical.id
        }

        let mergedMatrices = matrices.filter { extraMatrixIDs.contains($0.id) }
        if let earliestStart = matrices.map(\.startDate).min() {
            canonical.startDate = min(canonical.startDate, earliestStart)
        }
        if let latestEnd = matrices.map(\.endDateExclusive).max() {
            canonical.endDateExclusive = max(canonical.endDateExclusive, latestEnd)
        }
        canonical.periodGenerationMode = .custom
        canonical.updatedAt = max(canonical.updatedAt, now)
        for matrix in mergedMatrices {
            modelContext.delete(matrix)
        }
        return (mergedMatrices.count, true)
    }

    private func repairStaleImportedPlacements(
        items: [PersistedMatrixItem],
        rows: [PersistedMatrixRow],
        periods: [PersistedMatrixPeriod],
        matrixID: UUID,
        now: Date
    ) -> (repairedItemIDs: [UUID], didChange: Bool) {
        let rowsByID = rows.reduce(into: [UUID: PersistedMatrixRow]()) { result, row in
            result[row.id] = result[row.id] ?? row
        }
        let rowsByCategory = Dictionary(grouping: rows, by: \.lifeCategoryId)
        let periodIDs = Set(periods.map(\.id))
        var repairedItemIDs: [UUID] = []
        var didChange = false

        for item in items {
            let requiresPlacement = item.status == .planned || item.status == .catchUp
            let rowIsValid: Bool
            if let rowID = item.rowId {
                rowIsValid = rowsByID[rowID]?.lifeCategoryId == item.lifeCategoryId
            } else {
                rowIsValid = !requiresPlacement
            }
            let periodIsValid: Bool
            if let periodID = item.currentPeriodId {
                periodIsValid = periodIDs.contains(periodID)
            } else {
                periodIsValid = !requiresPlacement
            }
            guard !rowIsValid || !periodIsValid else { continue }

            let fromPeriodID = item.currentPeriodId
            let previousRowID = item.rowId
            let previousPeriodID = item.currentPeriodId
            let previousStart = item.placementStartDate
            let previousEnd = item.placementEndDateExclusive
            let previousStatus = item.status
            let previousReason = item.needsPlacementReason
            let previousCompletedAt = item.completedAt
            if !rowIsValid {
                let matchingRows = rowsByCategory[item.lifeCategoryId] ?? []
                item.rowId = matchingRows.count == 1 ? matchingRows[0].id : nil
            }
            if !periodIsValid {
                item.currentPeriodId = nil
                item.placementStartDate = nil
                item.placementEndDateExclusive = nil
            }

            if item.status != .completed, item.status != .skipped {
                if item.rowId == nil {
                    item.status = .needsPlacement
                    item.needsPlacementReason = .missingRow
                } else if item.currentPeriodId == nil {
                    item.status = .needsPlacement
                    item.needsPlacementReason = .missingPeriod
                }
                item.completedAt = nil
            }
            let itemDidChange = item.rowId != previousRowID
                || item.currentPeriodId != previousPeriodID
                || item.placementStartDate != previousStart
                || item.placementEndDateExclusive != previousEnd
                || item.status != previousStatus
                || item.needsPlacementReason != previousReason
                || item.completedAt != previousCompletedAt
            guard itemDidChange else { continue }

            item.updatedAt = max(item.updatedAt, now)
            repairedItemIDs.append(item.id)
            didChange = true
            modelContext.insert(PersistedMatrixTransition(
                matrixId: matrixID,
                itemId: item.id,
                fromPeriodId: fromPeriodID,
                toPeriodId: item.currentPeriodId,
                reason: .structuralRemap,
                resultingStatus: item.status,
                occurredAt: now
            ))
        }
        return (
            repairedItemIDs.sorted { $0.uuidString < $1.uuidString },
            didChange
        )
    }

    private func conflictSnapshot(
        rows: [PersistedMatrixRow],
        periods: [PersistedMatrixPeriod],
        items: [PersistedMatrixItem],
        recoveredConcurrentMatrixCount: Int = 0,
        staleItemIDs explicitStaleItemIDs: [UUID]? = nil
    ) -> MatrixConflictState {
        var overlappingIDs = Set<UUID>()
        for firstIndex in periods.indices {
            for secondIndex in periods.indices where secondIndex > firstIndex {
                let first = periods[firstIndex]
                let second = periods[secondIndex]
                if first.startDate < second.endDateExclusive,
                   second.startDate < first.endDateExclusive {
                    overlappingIDs.insert(first.id)
                    overlappingIDs.insert(second.id)
                }
            }
        }

        let rowByID = rows.reduce(into: [UUID: PersistedMatrixRow]()) { result, row in
            result[row.id] = result[row.id] ?? row
        }
        let periodIDs = Set(periods.map(\.id))
        let detectedStaleItemIDs = items.compactMap { item -> UUID? in
            let rowIsValid = item.rowId.flatMap { rowByID[$0] }?.lifeCategoryId
                == item.lifeCategoryId
            let periodIsValid = item.currentPeriodId.map(periodIDs.contains) ?? true
            return rowIsValid && periodIsValid ? nil : item.id
        }

        return MatrixConflictState(
            recoveredConcurrentMatrixCount: recoveredConcurrentMatrixCount,
            duplicateCategoryIDs: [],
            overlappingPeriodIDs: overlappingIDs.sorted { $0.uuidString < $1.uuidString },
            staleItemIDs: (explicitStaleItemIDs ?? detectedStaleItemIDs)
                .sorted { $0.uuidString < $1.uuidString }
        )
    }

    private func selectActiveMatrix(
        from matrices: [PersistedMatrix]
    ) -> PersistedMatrix? {
        if let activeMatrixID,
           let active = matrices.first(where: { $0.id == activeMatrixID }) {
            return active
        }
        let selected = matrices.sorted {
            if $0.createdAt != $1.createdAt {
                return $0.createdAt < $1.createdAt
            }
            return $0.id.uuidString < $1.id.uuidString
        }.first
        activeMatrixID = selected?.id
        return selected
    }

    @discardableResult
    private func publishPersistedState() throws -> MatrixConflictState? {
        let allMatrices = try fetchAll(PersistedMatrix.self)
        guard let active = selectActiveMatrix(from: allMatrices) else {
            publishEmpty()
            return nil
        }
        let persistedPeriods = try fetchAll(PersistedMatrixPeriod.self)
            .filter { $0.matrixId == active.id }
        let persistedRows = try fetchAll(PersistedMatrixRow.self)
            .filter { $0.matrixId == active.id }
        let persistedItems = try fetchAll(PersistedMatrixItem.self)
            .filter { $0.matrixId == active.id }
        publish(
            matrix: active,
            periods: persistedPeriods,
            rows: persistedRows,
            items: persistedItems
        )
        let conflict = conflictSnapshot(
            rows: persistedRows,
            periods: persistedPeriods,
            items: persistedItems,
            recoveredConcurrentMatrixCount: max(0, allMatrices.count - 1)
        )
        return conflict.isEmpty ? nil : conflict
    }

    private func reloadSnapshots(
        reportingRefreshError: Bool = false,
        conflictOverride: MatrixConflictState? = nil
    ) {
        do {
            let detectedConflict = try publishPersistedState()
            conflictState = conflictOverride?.isEmpty == false
                ? conflictOverride
                : detectedConflict
            if reportingRefreshError {
                lastRefreshError = nil
            }
        } catch {
            if reportingRefreshError {
                lastRefreshError = error.localizedDescription
            }
        }
    }

    private func publish(
        matrix persistedMatrix: PersistedMatrix,
        periods persistedPeriods: [PersistedMatrixPeriod],
        rows persistedRows: [PersistedMatrixRow],
        items persistedItems: [PersistedMatrixItem]
    ) {
        let periodValues = persistedPeriods.map(periodSnapshot).sorted(by: periodComesBefore)
        let rowValues = persistedRows.map(rowSnapshot).sorted(by: rowComesBefore)
        let itemValues = persistedItems.map(itemSnapshot).sorted(by: itemComesBefore)
        let matrixValue = MatrixConfigurationDraft(
            matrixID: persistedMatrix.id,
            name: persistedMatrix.name,
            startDate: persistedMatrix.startDate,
            endDateExclusive: persistedMatrix.endDateExclusive,
            periodGenerationMode: persistedMatrix.periodGenerationMode,
            rows: rowValues,
            periods: periodValues
        )
        if matrix != matrixValue || periods != periodValues || rows != rowValues {
            configurationRevision &+= 1
        }
        if items != itemValues {
            let previousByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
            let nextByID = Dictionary(uniqueKeysWithValues: itemValues.map { ($0.id, $0) })
            changedItemIDs = Set(previousByID.keys)
                .union(nextByID.keys)
                .filter { previousByID[$0] != nextByID[$0] }
            itemRevision &+= 1
        } else {
            changedItemIDs = []
        }
        matrix = matrixValue
        periods = periodValues
        rows = rowValues
        items = itemValues

        var index: [UUID: [UUID: [MatrixItemSnapshot]]] = [:]
        for item in itemValues {
            guard let rowID = item.rowID, let periodID = item.currentPeriodID else {
                continue
            }
            index[rowID, default: [:]][periodID, default: []].append(item)
        }
        itemsByCell = index
    }

    private func publishEmpty() {
        if matrix != nil || !periods.isEmpty || !rows.isEmpty {
            configurationRevision &+= 1
        }
        if !items.isEmpty {
            changedItemIDs = Set(items.map(\.id))
            itemRevision &+= 1
        } else {
            changedItemIDs = []
        }
        matrix = nil
        periods = []
        rows = []
        items = []
        itemsByCell = [:]
        conflictState = nil
    }

    private func periodSnapshot(_ value: PersistedMatrixPeriod) -> MatrixPeriodSnapshot {
        MatrixPeriodSnapshot(
            id: value.id,
            title: value.title,
            startDate: value.startDate,
            endDateExclusive: value.endDateExclusive,
            sortOrder: value.sortOrder
        )
    }

    private func rowSnapshot(_ value: PersistedMatrixRow) -> MatrixRowSnapshot {
        MatrixRowSnapshot(
            id: value.id,
            matrixID: value.matrixId,
            name: value.name,
            lifeCategoryID: value.lifeCategoryId,
            sortOrder: value.sortOrder
        )
    }

    private func itemSnapshot(_ value: PersistedMatrixItem) -> MatrixItemSnapshot {
        MatrixItemSnapshot(
            id: value.id,
            matrixID: value.matrixId,
            rowID: value.rowId,
            lifeCategoryID: value.lifeCategoryId,
            currentPeriodID: value.currentPeriodId,
            originalPeriodID: value.originalPeriodId,
            placementStartDate: value.placementStartDate,
            placementEndDateExclusive: value.placementEndDateExclusive,
            title: value.title,
            note: value.note,
            status: value.status,
            source: value.source,
            needsPlacementReason: value.needsPlacementReason,
            completedAt: value.completedAt,
            sortOrder: value.sortOrder,
            createdAt: value.createdAt,
            updatedAt: value.updatedAt
        )
    }

    private func transitionComesBefore(
        _ lhs: PersistedMatrixTransition,
        _ rhs: PersistedMatrixTransition
    ) -> Bool {
        if lhs.occurredAt != rhs.occurredAt {
            return lhs.occurredAt < rhs.occurredAt
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private func periodComesBefore(
        _ lhs: MatrixPeriodSnapshot,
        _ rhs: MatrixPeriodSnapshot
    ) -> Bool {
        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }
        if lhs.startDate != rhs.startDate {
            return lhs.startDate < rhs.startDate
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private func rowComesBefore(
        _ lhs: MatrixRowSnapshot,
        _ rhs: MatrixRowSnapshot
    ) -> Bool {
        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }
        if lhs.name != rhs.name {
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private func itemComesBefore(
        _ lhs: MatrixItemSnapshot,
        _ rhs: MatrixItemSnapshot
    ) -> Bool {
        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }
        if lhs.title != rhs.title {
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
