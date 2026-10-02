import Foundation
import SwiftData

@Model
final class MatrixStoreTestCategory {
    var id: UUID = UUID()
    var name: String = ""

    init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

@Model
final class MatrixStoreTestDDL {
    var id: UUID = UUID()
    var title: String = ""

    init(id: UUID = UUID(), title: String) {
        self.id = id
        self.title = title
    }
}

private enum MatrixStoreInjectedSaveFailure: Error {
    case expected
}

private final class MatrixStoreChangeCounter: @unchecked Sendable {
    var value = 0
}

@MainActor
private final class MatrixStoreSaveProbe {
    var attemptCount = 0
    var shouldFail = false

    func save(_ context: ModelContext) throws {
        attemptCount += 1
        if shouldFail {
            throw MatrixStoreInjectedSaveFailure.expected
        }
        try context.save()
    }
}

@MainActor
@main
enum MatrixStoreTests {
    private struct Harness {
        let container: ModelContainer
        let context: ModelContext
        let store: MatrixStore
    }

    static func main() throws {
        print("1 creation")
        try creationPersistsMatrixGeneratedPeriodsAndRows()
        print("2 repeated category rows")
        try repeatedCategoryRowsPersistAndAmbiguousRemapNeedsPlacement()
        print("2b imported duplicate row IDs")
        try importedDuplicateRowIDsAreRemovedWhenRepairedDraftIsApplied()
        print("3 empty title")
        try emptyItemTitleLeavesNoRecord()
        print("4 item inheritance")
        try itemCreationInheritsCategoryAndPlacementRange()
        print("5 manual migration")
        try manualMigrationResetsCatchUpAndAppendsOneTransition()
        print("6 rollover idempotency")
        try repeatedRolloverRefreshIsIdempotent()
        print("7 completion")
        try completionAndReopeningMaintainCompletedAt()
        print("8 skipping")
        try skippingPersistsTerminalState()
        print("9 item deletion")
        try deletingItemRemovesOnlyItsOwnTransitions()
        print("10 matrix deletion")
        try deletingMatrixPreservesCategoriesAndDDL()
        print("11 row deletion")
        try deletingRowNeedsPlacementWithoutTouchingDDL()
        print("12 preview")
        try configurationPreviewReportsImpactWithoutWriting()
        print("13 apply")
        try configurationApplyIsAtomicAndRemapsItems()
        print("14 mutation maintenance boundary")
        try mutationDoesNotRunRolloverMaintenanceAfterSaving()
        print("15 deletion maintenance boundary")
        try deletionsDoNotRunRolloverMaintenance()
        print("16 terminal reconciliation conflicts")
        try terminalTransitionsRequireLaterReopened()
        print("17 placement reconciliation")
        try importedPlacementReconciliationIsAtomic()
        print("18 save count and rollback reload")
        try mutationsSaveOnceAndFailureReloadsReadOnly()
        print("19 terminal migration placement")
        try terminalMigrationsPreservePlacementOnRefresh()
        print("20 unplaced terminal state")
        try unplacedTerminalsSurviveRefresh()
        print("21 reopened automatic timeline")
        try reopenedDoesNotReviveTerminalIntervalAutomaticPlacement()
        print("22 generation mode round trip")
        try generationModesRoundTripAcrossCreateApplyAndRefresh()
        print("23 generated period identity")
        try nameOnlyGeneratedEditPreservesPeriodAndItemIdentity()
        print("24 generated extension identity")
        try generatedExtensionsReserveExactPeriodIDs()
        print("25 imported refresh conflicts")
        try importedRefreshRepairsStateAndDeduplicatesHistory()
        print("26 long-inactive rollover")
        try longInactiveRefreshMovesEveryItemOnceToSuppliedCurrentPeriod()
        print("27 failed refresh cache")
        try failedRefreshPreservesPublishedSnapshotAndReportsError()
        print("28 imported structure recovery")
        try importedStructureConflictsAreSurfacedAndRepairable()
        print("29 concurrent root recovery")
        try concurrentMatrixRootsConsolidateWithoutDataLoss()
        print("30 completion restores prior state")
        try completionReversalRestoresCapturedPriorStatusAcrossRefresh()
        print("31 terminal structure remap")
        try structuralRemapPreservesTerminalStatusImmediatelyAndAfterRefresh()
        print("32 generated custom titles")
        try generatedCustomTitlesPersistAcrossExtensionAndRefresh()
        print("33 exact edit impact")
        try editImpactCountsRowMovesAndNewlyUnplacedOnly()
        print("34 imported missing period repair")
        try importedMissingPeriodBecomesNeedsPlacementOnce()
        print("35 skipped item ignores stale reopen")
        try skippedItemIgnoresLaterReopenedTransition()
        print("36 changed item publication")
        try storePublishesOnlyChangedItemIDs()
        print("37 no-op refresh is silent")
        try noOpRefreshLeavesMatrixViewReadsUntouched()
        print("MatrixStoreTests: 13 required + 8 fix + 1 generation-mode + 3 generated-identity + 3 refresh + 2 conflict-recovery + completion-restore + terminal-remap + exact-impact scenarios passed")
    }

    private static func creationPersistsMatrixGeneratedPeriodsAndRows() throws {
        let harness = try makeHarness()
        let draft = weeklyDraft(rowCount: 2)

        try harness.store.createMatrix(from: draft, now: day(0))

        let verification = ModelContext(harness.container)
        let matrices = try fetch(PersistedMatrix.self, from: verification)
        let periods = try fetch(PersistedMatrixPeriod.self, from: verification)
        let rows = try fetch(PersistedMatrixRow.self, from: verification)
        precondition(matrices.count == 1)
        precondition(periods.count == 2)
        precondition(rows.count == 2)
        precondition(periods.map(\.sortOrder).sorted() == [0, 1])
        precondition(rows.map(\.sortOrder).sorted() == [0, 1])
        precondition(harness.store.matrix?.matrixID == draft.matrixID)
        precondition(harness.store.periods.count == 2)
        precondition(harness.store.rows.count == 2)
    }

    private static func repeatedCategoryRowsPersistAndAmbiguousRemapNeedsPlacement() throws {
        let harness = try makeHarness()
        let matrixID = id(10)
        let categoryID = id(11)
        let repeatedRows = [
            row(id: id(12), matrixID: matrixID, categoryID: categoryID, order: 0),
            row(id: id(13), matrixID: matrixID, categoryID: categoryID, order: 1),
            row(id: id(14), matrixID: matrixID, categoryID: categoryID, order: 2),
        ]
        let draft = MatrixConfigurationDraft(
            matrixID: matrixID,
            name: "Repeated category",
            startDate: day(0),
            endDateExclusive: day(14),
            periodGenerationMode: .weekly,
            rows: repeatedRows
        )

        try harness.store.createMatrix(from: draft, now: day(0))
        try harness.store.createItem(
            title: "Choose a track",
            note: "",
            rowID: repeatedRows[0].id,
            periodID: harness.store.periods[0].id,
            now: day(1)
        )

        var edited = harness.store.matrix!
        edited.rows = Array(repeatedRows.dropFirst())
        try harness.store.applyConfigurationChange(edited, now: day(2))

        let matrices = try fetch(PersistedMatrix.self, from: harness.context)
        let rows = try fetch(PersistedMatrixRow.self, from: harness.context)
        let item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(matrices.count == 1)
        precondition(rows.count == 2)
        precondition(Set(rows.map(\.lifeCategoryId)) == [categoryID])
        precondition(item.rowId == nil)
        precondition(item.status == .needsPlacement)
        precondition(item.needsPlacementReason == .missingRow)
    }

    private static func importedDuplicateRowIDsAreRemovedWhenRepairedDraftIsApplied() throws {
        let harness = try makeHarness()
        let draft = weeklyDraft(rowCount: 1)
        try harness.store.createMatrix(from: draft, now: day(0))

        let duplicatedID = draft.rows[0].id
        harness.context.insert(PersistedMatrixRow(
            id: duplicatedID,
            matrixId: draft.matrixID,
            name: "Imported duplicate",
            lifeCategoryId: id(220),
            sortOrder: 1,
            createdAt: day(1),
            updatedAt: day(1)
        ))
        try harness.context.save()
        harness.store.refresh(now: day(2))

        guard var repairedDraft = harness.store.matrix else {
            preconditionFailure("Imported Matrix must remain available for repair")
        }
        precondition(repairedDraft.rows.count == 2)
        precondition(Set(repairedDraft.rows.map(\.id)).count == 1)
        repairedDraft.rows = MatrixRowEditingPolicy.repairDuplicateIDs(in: repairedDraft.rows)

        try harness.store.applyConfigurationChange(repairedDraft, now: day(3))

        let persistedRows = try fetch(PersistedMatrixRow.self, from: harness.context)
            .filter { $0.matrixId == draft.matrixID }
        precondition(persistedRows.count == 2)
        precondition(Set(persistedRows.map(\.id)).count == 2)
    }

    private static func emptyItemTitleLeavesNoRecord() throws {
        let harness = try configuredHarness()
        let rowID = harness.store.rows[0].id
        let periodID = harness.store.periods[0].id

        do {
            try harness.store.createItem(
                title: "  \n ",
                note: "No insert",
                rowID: rowID,
                periodID: periodID,
                now: day(1)
            )
            preconditionFailure("Empty item titles must fail")
        } catch MatrixStoreError.emptyTitle {
            // Expected.
        }

        let items = try fetch(PersistedMatrixItem.self, from: harness.context)
        let transitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(items.isEmpty)
        precondition(transitions.isEmpty)
    }

    private static func itemCreationInheritsCategoryAndPlacementRange() throws {
        let harness = try configuredHarness()
        let row = harness.store.rows[0]
        let period = harness.store.periods[0]

        try harness.store.createItem(
            title: "Read chapter",
            note: "Pages 1-20",
            rowID: row.id,
            periodID: period.id,
            now: day(1)
        )

        let item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.rowId == row.id)
        precondition(item.lifeCategoryId == row.lifeCategoryID)
        precondition(item.currentPeriodId == period.id)
        precondition(item.originalPeriodId == period.id)
        precondition(item.placementStartDate == period.startDate)
        precondition(item.placementEndDateExclusive == period.endDateExclusive)
        let transition = try only(fetch(PersistedMatrixTransition.self, from: harness.context))
        precondition(transition.reason == .created)
        precondition(transition.toPeriodId == period.id)
    }

    private static func manualMigrationResetsCatchUpAndAppendsOneTransition() throws {
        let harness = try configuredHarness()
        let row = harness.store.rows[0]
        let source = harness.store.periods[0]
        let target = harness.store.periods[1]
        try harness.store.createItem(
            title: "Carry me",
            note: "",
            rowID: row.id,
            periodID: source.id,
            now: day(1)
        )
        harness.store.refresh(now: day(8))
        let itemID = harness.store.items[0].id
        let beforeCount = try fetch(PersistedMatrixTransition.self, from: harness.context).count

        try harness.store.migrateItem(id: itemID, to: target.id, now: day(9))

        let item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.currentPeriodId == target.id)
        precondition(item.status == .planned)
        precondition(item.completedAt == nil)
        let transitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(transitions.count == beforeCount + 1)
        precondition(transitions.max(by: { $0.occurredAt < $1.occurredAt })?.reason == .manualMigration)
    }

    private static func repeatedRolloverRefreshIsIdempotent() throws {
        let harness = try configuredHarness()
        try harness.store.createItem(
            title: "Overdue",
            note: "",
            rowID: harness.store.rows[0].id,
            periodID: harness.store.periods[0].id,
            now: day(1)
        )

        harness.store.refresh(now: day(8))
        let firstTransitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        let firstAutomatic = firstTransitions.filter { $0.reason == .automaticCatchUp }
        precondition(firstAutomatic.count == 1)
        precondition(harness.store.items[0].status == .catchUp)
        precondition(harness.store.items[0].currentPeriodID == harness.store.periods[1].id)

        harness.store.refresh(now: day(8))
        let secondTransitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(secondTransitions.filter { $0.reason == .automaticCatchUp }.count == 1)
        precondition(secondTransitions.count == firstTransitions.count)
    }

    private static func completionAndReopeningMaintainCompletedAt() throws {
        let harness = try configuredHarness()
        let itemID = try createOneItem(in: harness)

        try harness.store.setItemCompleted(id: itemID, isCompleted: true, now: day(2))
        var item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.status == .completed)
        precondition(item.completedAt == day(2))

        try harness.store.setItemCompleted(id: itemID, isCompleted: false, now: day(3))
        item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.status == .planned)
        precondition(item.completedAt == nil)
        let reasons = try fetch(PersistedMatrixTransition.self, from: harness.context)
            .sorted { $0.occurredAt < $1.occurredAt }
            .map(\.reason)
        precondition(reasons == [.created, .completed, .reopened])
    }

    private static func skippingPersistsTerminalState() throws {
        let harness = try configuredHarness()
        let itemID = try createOneItem(in: harness)

        try harness.store.skipItem(id: itemID, now: day(2))
        var item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.status == .skipped)
        precondition(item.currentPeriodId == harness.store.periods[0].id)
        var transitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(transitions.filter { $0.reason == .skipped }.count == 1)
        precondition(transitions.filter { $0.reason == .automaticCatchUp }.isEmpty)

        item.status = .planned
        item.updatedAt = day(3)
        try harness.context.save()
        harness.store.refresh(now: day(3))
        item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.status == .skipped)

        harness.context.insert(PersistedMatrixTransition(
            matrixId: item.matrixId,
            itemId: item.id,
            fromPeriodId: item.currentPeriodId,
            toPeriodId: item.currentPeriodId,
            reason: .reopened,
            resultingStatus: .planned,
            occurredAt: day(4)
        ))
        try harness.context.save()
        harness.store.refresh(now: day(4))
        item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.status == .skipped)
        transitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(transitions.max(by: { $0.occurredAt < $1.occurredAt })?.reason == .reopened)
    }

    private static func deletingItemRemovesOnlyItsOwnTransitions() throws {
        let harness = try configuredHarness()
        let firstID = try createOneItem(in: harness, title: "First")
        let secondID = try createOneItem(in: harness, title: "Second")

        try harness.store.deleteItem(id: firstID)

        let items = try fetch(PersistedMatrixItem.self, from: harness.context)
        let transitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(items.map(\.id) == [secondID])
        precondition(transitions.count == 1)
        precondition(transitions[0].itemId == secondID)
    }

    private static func deletingMatrixPreservesCategoriesAndDDL() throws {
        let harness = try configuredHarness()
        let deletedMatrixID = harness.store.matrix!.matrixID
        let deletedItemID = try createOneItem(in: harness)
        let category = MatrixStoreTestCategory(name: "Study")
        let ddl = MatrixStoreTestDDL(title: "Exam")
        harness.context.insert(category)
        harness.context.insert(ddl)

        let survivorDraft = weeklyDraft(matrixID: id(80), rowCount: 1, name: "Survivor")
        try harness.store.createMatrix(from: survivorDraft, now: day(0))
        precondition(harness.store.matrix?.matrixID == survivorDraft.matrixID)
        try harness.store.deleteMatrix(id: deletedMatrixID)

        let matrices = try fetch(PersistedMatrix.self, from: harness.context)
        precondition(matrices.map(\.id) == [survivorDraft.matrixID])
        let periods = try fetch(PersistedMatrixPeriod.self, from: harness.context)
        let rows = try fetch(PersistedMatrixRow.self, from: harness.context)
        let items = try fetch(PersistedMatrixItem.self, from: harness.context)
        let transitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        let categories = try fetch(MatrixStoreTestCategory.self, from: harness.context)
        let ddls = try fetch(MatrixStoreTestDDL.self, from: harness.context)
        precondition(periods.allSatisfy { $0.matrixId != deletedMatrixID })
        precondition(rows.allSatisfy { $0.matrixId != deletedMatrixID })
        precondition(items.allSatisfy { $0.id != deletedItemID })
        precondition(transitions.allSatisfy { $0.itemId != deletedItemID })
        precondition(categories.map(\.id) == [category.id])
        precondition(ddls.map(\.id) == [ddl.id])
    }

    private static func deletingRowNeedsPlacementWithoutTouchingDDL() throws {
        let harness = try configuredHarness()
        let itemID = try createOneItem(in: harness)
        let ddl = MatrixStoreTestDDL(title: "Keep me")
        harness.context.insert(ddl)
        try harness.context.save()
        var draft = harness.store.matrix!
        draft.rows = []

        try harness.store.applyConfigurationChange(draft, now: day(2))

        let item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.id == itemID)
        precondition(item.rowId == nil)
        precondition(item.status == .needsPlacement)
        precondition(item.needsPlacementReason == .missingRow)
        let ddls = try fetch(MatrixStoreTestDDL.self, from: harness.context)
        precondition(ddls.map(\.id) == [ddl.id])
    }

    private static func configurationPreviewReportsImpactWithoutWriting() throws {
        let harness = try customConfiguredHarness()
        let existingRow = harness.store.rows[0]
        let oldPeriods = harness.store.periods
        try harness.store.createItem(title: "Moves", note: "", rowID: existingRow.id, periodID: oldPeriods[0].id, now: day(1))
        try harness.store.createItem(title: "Unplaced", note: "", rowID: existingRow.id, periodID: oldPeriods[1].id, now: day(1))
        let beforeItems = try persistedItemValues(in: harness.context)
        let beforeTransitions = try fetch(PersistedMatrixTransition.self, from: harness.context).count
        var draft = harness.store.matrix!
        draft.periodGenerationMode = .custom
        draft.periods = [period(id: id(91), title: "Replacement", start: 0, end: 7, order: 0)]

        let impact = try harness.store.previewConfigurationChange(draft)

        precondition(impact == MatrixEditImpact(movedItemCount: 1, needsPlacementItemCount: 1))
        let afterItems = try persistedItemValues(in: harness.context)
        let afterTransitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        let afterPeriodIDs = try fetch(PersistedMatrixPeriod.self, from: harness.context)
            .map { $0.id }
            .sorted(by: uuidLess)
        precondition(afterItems == beforeItems)
        precondition(afterTransitions.count == beforeTransitions)
        precondition(afterPeriodIDs == oldPeriods.map { $0.id }.sorted(by: uuidLess))
    }

    private static func configurationApplyIsAtomicAndRemapsItems() throws {
        let harness = try customConfiguredHarness()
        let existingRow = harness.store.rows[0]
        let oldPeriods = harness.store.periods
        try harness.store.createItem(title: "Moves", note: "", rowID: existingRow.id, periodID: oldPeriods[0].id, now: day(1))
        try harness.store.createItem(title: "Unplaced", note: "", rowID: existingRow.id, periodID: oldPeriods[1].id, now: day(1))

        var invalid = harness.store.matrix!
        invalid.name = "Must not leak"
        invalid.rows.append(row(id: existingRow.id, matrixID: invalid.matrixID, categoryID: id(96), order: 1))
        let beforeMatrix = try only(fetch(PersistedMatrix.self, from: harness.context))
        let beforeName = beforeMatrix.name
        let beforePeriodIDs = try fetch(PersistedMatrixPeriod.self, from: harness.context).map(\.id).sorted(by: uuidLess)
        let beforeItemValues = try persistedItemValues(in: harness.context)
        do {
            try harness.store.applyConfigurationChange(invalid, now: day(2))
            preconditionFailure("Invalid configuration must fail atomically")
        } catch MatrixStoreError.invalidConfiguration(.duplicateCategoryBinding) {
            // Expected.
        }
        let matrixAfterInvalid = try only(fetch(PersistedMatrix.self, from: harness.context))
        let periodsAfterInvalid = try fetch(PersistedMatrixPeriod.self, from: harness.context)
            .map { $0.id }
            .sorted(by: uuidLess)
        let itemsAfterInvalid = try persistedItemValues(in: harness.context)
        precondition(matrixAfterInvalid.name == beforeName)
        precondition(periodsAfterInvalid == beforePeriodIDs)
        precondition(itemsAfterInvalid == beforeItemValues)

        var valid = harness.store.matrix!
        valid.name = "Updated atomically"
        valid.periodGenerationMode = .custom
        valid.periods = [period(id: id(97), title: "Replacement", start: 0, end: 7, order: 0)]
        let transitionCount = try fetch(PersistedMatrixTransition.self, from: harness.context).count
        try harness.store.applyConfigurationChange(valid, now: day(2))

        let matrixAfterValid = try only(fetch(PersistedMatrix.self, from: harness.context))
        let periodIDsAfterValid = try fetch(PersistedMatrixPeriod.self, from: harness.context).map { $0.id }
        precondition(matrixAfterValid.name == "Updated atomically")
        precondition(periodIDsAfterValid == [id(97)])
        let items = try fetch(PersistedMatrixItem.self, from: harness.context).sorted { $0.title < $1.title }
        precondition(items[0].title == "Moves")
        precondition(items[0].currentPeriodId == id(97))
        precondition(items[0].status == .planned)
        precondition(items[1].title == "Unplaced")
        precondition(items[1].currentPeriodId == nil)
        precondition(items[1].status == .needsPlacement)
        let transitionsAfterValid = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(transitionsAfterValid.count == transitionCount + 2)
    }

    private static func mutationDoesNotRunRolloverMaintenanceAfterSaving() throws {
        let probe = MatrixStoreSaveProbe()
        let harness = try customConfiguredHarness(saveAction: probe.save)
        let firstPeriod = harness.store.periods[0]
        let secondPeriod = harness.store.periods[1]
        let itemID = try createOneItem(in: harness, title: "Update only")
        probe.attemptCount = 0

        try harness.store.placeItem(
            id: itemID,
            rowID: harness.store.rows[0].id,
            periodID: firstPeriod.id,
            now: day(8)
        )
        var item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(probe.attemptCount == 0)
        precondition(item.currentPeriodId == firstPeriod.id)
        precondition(item.status == .planned)

        try harness.store.updateItem(
            id: itemID,
            title: "Updated without maintenance",
            note: "",
            now: day(8)
        )

        item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        var transitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(probe.attemptCount == 1)
        precondition(item.currentPeriodId == firstPeriod.id)
        precondition(item.status == .planned)
        precondition(transitions.filter { $0.reason == .automaticCatchUp }.isEmpty)

        harness.store.refresh(now: day(8))
        item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        transitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(item.currentPeriodId == secondPeriod.id)
        precondition(item.status == .catchUp)
        precondition(transitions.filter { $0.reason == .automaticCatchUp }.count == 1)
        precondition(probe.attemptCount == 2)
    }

    private static func deletionsDoNotRunRolloverMaintenance() throws {
        let itemHarness = try relativeConfiguredHarness(matrixID: id(110))
        let expiredPeriodID = itemHarness.store.periods[0].id
        let deletedID = try createOneRelativeItem(in: itemHarness, title: "Delete me")
        let survivorID = try createOneRelativeItem(in: itemHarness, title: "Do not move me")

        try itemHarness.store.deleteItem(id: deletedID)

        var survivor = try only(fetch(PersistedMatrixItem.self, from: itemHarness.context))
        var survivorTransitions = try fetch(PersistedMatrixTransition.self, from: itemHarness.context)
            .filter { $0.itemId == survivorID }
        precondition(survivor.id == survivorID)
        precondition(survivor.currentPeriodId == expiredPeriodID)
        precondition(survivor.status == .planned)
        precondition(survivorTransitions.map(\.reason) == [.created])

        let matrixHarness = try relativeConfiguredHarness(matrixID: id(120))
        let matrixSurvivorID = try createOneRelativeItem(
            in: matrixHarness,
            title: "Survive matrix deletion"
        )
        let survivorPeriodID = matrixHarness.store.periods[0].id
        let deletedMatrixID = id(130)
        try matrixHarness.store.createMatrix(
            from: relativeDraft(matrixID: deletedMatrixID),
            now: Date.now.addingTimeInterval(-14 * 86_400)
        )

        try matrixHarness.store.deleteMatrix(id: deletedMatrixID)

        survivor = try only(fetch(PersistedMatrixItem.self, from: matrixHarness.context))
        survivorTransitions = try fetch(PersistedMatrixTransition.self, from: matrixHarness.context)
            .filter { $0.itemId == matrixSurvivorID }
        precondition(survivor.id == matrixSurvivorID)
        precondition(survivor.currentPeriodId == survivorPeriodID)
        precondition(survivor.status == .planned)
        precondition(survivorTransitions.map(\.reason) == [.created])
    }

    private static func terminalTransitionsRequireLaterReopened() throws {
        let completedHarness = try customConfiguredHarness()
        let completedID = try createOneItem(in: completedHarness, title: "Completed terminal")
        let completedPeriod = completedHarness.store.periods[0]
        let laterPeriod = completedHarness.store.periods[1]
        try completedHarness.store.setItemCompleted(
            id: completedID,
            isCompleted: true,
            now: day(2)
        )
        completedHarness.context.insert(PersistedMatrixTransition(
            matrixId: completedHarness.store.matrix!.matrixID,
            itemId: completedID,
            fromPeriodId: completedPeriod.id,
            toPeriodId: laterPeriod.id,
            reason: .automaticCatchUp,
            resultingStatus: .catchUp,
            idempotencyKey: "imported-after-completed",
            occurredAt: day(3)
        ))
        try completedHarness.context.save()

        completedHarness.store.refresh(now: day(3))

        var item = try only(fetch(PersistedMatrixItem.self, from: completedHarness.context))
        precondition(item.status == .completed)
        precondition(item.completedAt == day(2))
        precondition(item.currentPeriodId == completedPeriod.id)
        precondition(item.placementStartDate == completedPeriod.startDate)
        precondition(item.placementEndDateExclusive == completedPeriod.endDateExclusive)

        completedHarness.context.insert(PersistedMatrixTransition(
            matrixId: item.matrixId,
            itemId: item.id,
            fromPeriodId: completedPeriod.id,
            toPeriodId: completedPeriod.id,
            reason: .reopened,
            resultingStatus: .planned,
            occurredAt: day(4)
        ))
        completedHarness.context.insert(PersistedMatrixTransition(
            matrixId: item.matrixId,
            itemId: item.id,
            fromPeriodId: completedPeriod.id,
            toPeriodId: laterPeriod.id,
            reason: .manualMigration,
            resultingStatus: .planned,
            occurredAt: day(5)
        ))
        item.updatedAt = day(6)
        try completedHarness.context.save()
        completedHarness.store.refresh(now: day(5))
        item = try only(fetch(PersistedMatrixItem.self, from: completedHarness.context))
        precondition(item.status == .planned)
        precondition(item.completedAt == nil)
        precondition(item.currentPeriodId == laterPeriod.id)

        let skippedHarness = try customConfiguredHarness()
        let skippedID = try createOneItem(in: skippedHarness, title: "Skipped terminal")
        let skippedPeriod = skippedHarness.store.periods[0]
        let skippedLaterPeriod = skippedHarness.store.periods[1]
        try skippedHarness.store.skipItem(id: skippedID, now: day(2))
        skippedHarness.context.insert(PersistedMatrixTransition(
            matrixId: skippedHarness.store.matrix!.matrixID,
            itemId: skippedID,
            fromPeriodId: skippedPeriod.id,
            toPeriodId: skippedLaterPeriod.id,
            reason: .structuralRemap,
            resultingStatus: .planned,
            occurredAt: day(3)
        ))
        try skippedHarness.context.save()

        skippedHarness.store.refresh(now: day(3))

        item = try only(fetch(PersistedMatrixItem.self, from: skippedHarness.context))
        precondition(item.status == .skipped)
        precondition(item.currentPeriodId == skippedLaterPeriod.id)
        precondition(item.placementStartDate == skippedLaterPeriod.startDate)
        precondition(item.placementEndDateExclusive == skippedLaterPeriod.endDateExclusive)
    }

    private static func importedPlacementReconciliationIsAtomic() throws {
        let harness = try customConfiguredHarness()
        let itemID = try createOneItem(in: harness, title: "Imported placement")
        let firstPeriod = harness.store.periods[0]
        let secondPeriod = harness.store.periods[1]
        harness.context.insert(PersistedMatrixTransition(
            matrixId: harness.store.matrix!.matrixID,
            itemId: itemID,
            fromPeriodId: firstPeriod.id,
            toPeriodId: secondPeriod.id,
            reason: .manualMigration,
            resultingStatus: .planned,
            occurredAt: day(3)
        ))
        try harness.context.save()

        harness.store.refresh(now: day(3))

        var item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.currentPeriodId == secondPeriod.id)
        precondition(item.placementStartDate == secondPeriod.startDate)
        precondition(item.placementEndDateExclusive == secondPeriod.endDateExclusive)
        precondition(item.status == .planned)
        let unchangedDraft = harness.store.matrix!
        let impact = try harness.store.previewConfigurationChange(unchangedDraft)
        precondition(impact == MatrixEditImpact())
        try harness.store.applyConfigurationChange(unchangedDraft, now: day(3))
        item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.currentPeriodId == secondPeriod.id)

        harness.context.insert(PersistedMatrixTransition(
            matrixId: item.matrixId,
            itemId: item.id,
            fromPeriodId: secondPeriod.id,
            toPeriodId: nil,
            reason: .structuralRemap,
            resultingStatus: .planned,
            occurredAt: day(4)
        ))
        try harness.context.save()
        harness.store.refresh(now: day(4))

        item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.currentPeriodId == nil)
        precondition(item.placementStartDate == nil)
        precondition(item.placementEndDateExclusive == nil)
        precondition(item.status == .needsPlacement)
        precondition(item.needsPlacementReason == .missingPeriod)
    }

    private static func mutationsSaveOnceAndFailureReloadsReadOnly() throws {
        let probe = MatrixStoreSaveProbe()
        let harness = try customConfiguredHarness(saveAction: probe.save)
        let firstPeriod = harness.store.periods[0]
        let itemID = try createOneItem(in: harness, title: "Before failure")
        probe.attemptCount = 0
        probe.shouldFail = true

        do {
            try harness.store.updateItem(
                id: itemID,
                title: "Must roll back",
                note: "Must roll back",
                now: day(8)
            )
            preconditionFailure("Injected save failure must be surfaced")
        } catch MatrixStoreError.saveFailed {
            // Expected.
        }

        precondition(probe.attemptCount == 1)
        let verification = ModelContext(harness.container)
        let persisted = try only(fetch(PersistedMatrixItem.self, from: verification))
        let transitions = try fetch(PersistedMatrixTransition.self, from: verification)
        precondition(persisted.title == "Before failure")
        precondition(persisted.note == "")
        precondition(persisted.currentPeriodId == firstPeriod.id)
        precondition(persisted.status == .planned)
        precondition(transitions.map(\.reason) == [.created])
        precondition(harness.store.items.count == 1)
        precondition(harness.store.items[0].title == "Before failure")
        precondition(harness.store.items[0].currentPeriodID == firstPeriod.id)
        precondition(harness.store.items[0].status == .planned)
    }

    private static func terminalMigrationsPreservePlacementOnRefresh() throws {
        let completedHarness = try customConfiguredHarness()
        let completedID = try createOneItem(in: completedHarness, title: "Completed moves")
        let completedDestination = completedHarness.store.periods[1]
        try completedHarness.store.setItemCompleted(id: completedID, isCompleted: true, now: day(2))
        try completedHarness.store.migrateItem(id: completedID, to: completedDestination.id, now: day(3))
        completedHarness.store.refresh(now: day(4))

        var item = try only(fetch(PersistedMatrixItem.self, from: completedHarness.context))
        precondition(item.status == .completed)
        precondition(item.completedAt == day(2))
        precondition(item.currentPeriodId == completedDestination.id)
        precondition(item.placementStartDate == completedDestination.startDate)
        precondition(item.placementEndDateExclusive == completedDestination.endDateExclusive)

        let skippedHarness = try customConfiguredHarness()
        let skippedID = try createOneItem(in: skippedHarness, title: "Skipped moves")
        let skippedDestination = skippedHarness.store.periods[1]
        try skippedHarness.store.skipItem(id: skippedID, now: day(2))
        try skippedHarness.store.migrateItem(id: skippedID, to: skippedDestination.id, now: day(3))
        skippedHarness.store.refresh(now: day(4))

        item = try only(fetch(PersistedMatrixItem.self, from: skippedHarness.context))
        precondition(item.status == .skipped)
        precondition(item.completedAt == nil)
        precondition(item.currentPeriodId == skippedDestination.id)
        precondition(item.placementStartDate == skippedDestination.startDate)
        precondition(item.placementEndDateExclusive == skippedDestination.endDateExclusive)
    }

    private static func unplacedTerminalsSurviveRefresh() throws {
        let completedHarness = try customConfiguredHarness()
        let completedID = try createOneItem(in: completedHarness, title: "Completed unplaced")
        let completedSource = completedHarness.store.periods[0]
        completedHarness.context.insert(PersistedMatrixTransition(
            matrixId: completedHarness.store.matrix!.matrixID,
            itemId: completedID,
            fromPeriodId: completedSource.id,
            toPeriodId: nil,
            reason: .structuralRemap,
            resultingStatus: .needsPlacement,
            occurredAt: day(2)
        ))
        try completedHarness.context.save()
        completedHarness.store.refresh(now: day(2))
        try completedHarness.store.setItemCompleted(id: completedID, isCompleted: true, now: day(3))
        completedHarness.store.refresh(now: day(4))

        var item = try only(fetch(PersistedMatrixItem.self, from: completedHarness.context))
        precondition(item.status == .completed)
        precondition(item.completedAt == day(3))
        precondition(item.currentPeriodId == nil)
        precondition(item.placementStartDate == nil)
        precondition(item.placementEndDateExclusive == nil)

        let skippedHarness = try customConfiguredHarness()
        let skippedID = try createOneItem(in: skippedHarness, title: "Skipped unplaced")
        let skippedSource = skippedHarness.store.periods[0]
        skippedHarness.context.insert(PersistedMatrixTransition(
            matrixId: skippedHarness.store.matrix!.matrixID,
            itemId: skippedID,
            fromPeriodId: skippedSource.id,
            toPeriodId: nil,
            reason: .structuralRemap,
            resultingStatus: .needsPlacement,
            occurredAt: day(2)
        ))
        try skippedHarness.context.save()
        skippedHarness.store.refresh(now: day(2))
        try skippedHarness.store.skipItem(id: skippedID, now: day(3))
        skippedHarness.store.refresh(now: day(4))

        item = try only(fetch(PersistedMatrixItem.self, from: skippedHarness.context))
        precondition(item.status == .skipped)
        precondition(item.completedAt == nil)
        precondition(item.currentPeriodId == nil)
        precondition(item.placementStartDate == nil)
        precondition(item.placementEndDateExclusive == nil)
    }

    private static func reopenedDoesNotReviveTerminalIntervalAutomaticPlacement() throws {
        let harness = try customConfiguredHarness()
        let itemID = try createOneItem(in: harness, title: "Reopened automatic")
        let source = harness.store.periods[0]
        let automaticDestination = harness.store.periods[1]
        try harness.store.setItemCompleted(id: itemID, isCompleted: true, now: day(2))
        harness.context.insert(PersistedMatrixTransition(
            matrixId: harness.store.matrix!.matrixID,
            itemId: itemID,
            fromPeriodId: source.id,
            toPeriodId: automaticDestination.id,
            reason: .automaticCatchUp,
            resultingStatus: .catchUp,
            idempotencyKey: "terminal-interval-automatic",
            occurredAt: day(3)
        ))
        harness.context.insert(PersistedMatrixTransition(
            matrixId: harness.store.matrix!.matrixID,
            itemId: itemID,
            fromPeriodId: source.id,
            toPeriodId: source.id,
            reason: .reopened,
            resultingStatus: .planned,
            occurredAt: day(4)
        ))
        try harness.context.save()

        harness.store.refresh(now: day(4))

        let item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.status == .planned)
        precondition(item.completedAt == nil)
        precondition(item.currentPeriodId == source.id)
        precondition(item.placementStartDate == source.startDate)
        precondition(item.placementEndDateExclusive == source.endDateExclusive)
    }

    private static func generationModesRoundTripAcrossCreateApplyAndRefresh() throws {
        let harness = try makeHarness()
        let weekly = weeklyDraft(rowCount: 1)
        try harness.store.createMatrix(from: weekly, now: day(0))
        precondition(harness.store.matrix?.periodGenerationMode == .weekly)
        let persistedWeekly = try only(fetch(PersistedMatrix.self, from: harness.context))
        precondition(persistedWeekly.periodGenerationMode == .weekly)

        var fixed = harness.store.matrix!
        fixed.periodGenerationMode = .fixedDays(5)
        try harness.store.applyConfigurationChange(fixed, now: day(1))
        precondition(harness.store.matrix?.periodGenerationMode == .fixedDays(5))
        let persistedFixed = try only(fetch(PersistedMatrix.self, from: harness.context))
        precondition(persistedFixed.periodGenerationMode == .fixedDays(5))

        var custom = harness.store.matrix!
        custom.periodGenerationMode = .custom
        custom.periods = harness.store.periods
        try harness.store.applyConfigurationChange(custom, now: day(2))
        harness.store.refresh(now: day(2))
        precondition(harness.store.matrix?.periodGenerationMode == .custom)
        let persistedCustom = try only(fetch(PersistedMatrix.self, from: harness.context))
        precondition(persistedCustom.periodGenerationMode == .custom)
    }

    private static func nameOnlyGeneratedEditPreservesPeriodAndItemIdentity() throws {
        let harness = try configuredHarness()
        let originalPeriodIDs = harness.store.periods.map(\.id)
        let itemID = try createOneItem(in: harness, title: "Keep identity")
        let originalItem = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(originalItem.id == itemID)
        let originalPlacementID = originalItem.currentPeriodId

        var renamed = harness.store.matrix!
        renamed.name = "Renamed only"
        let impact = try harness.store.previewConfigurationChange(renamed)
        precondition(impact == MatrixEditImpact())

        try harness.store.applyConfigurationChange(renamed, now: day(1))
        precondition(harness.store.periods.map(\.id) == originalPeriodIDs)
        let persistedItem = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(persistedItem.id == itemID)
        precondition(persistedItem.currentPeriodId == originalPlacementID)
        precondition(persistedItem.placementStartDate == originalItem.placementStartDate)
        precondition(persistedItem.placementEndDateExclusive == originalItem.placementEndDateExclusive)
    }

    private static func generatedExtensionsReserveExactPeriodIDs() throws {
        let leadingHarness = try configuredHarness()
        let leadingOriginalIDs = leadingHarness.store.periods.map(\.id)
        let firstLeadingItemID = try createOneItem(in: leadingHarness, title: "First exact")
        try leadingHarness.store.createItem(
            title: "Second exact",
            note: "",
            rowID: leadingHarness.store.rows[0].id,
            periodID: leadingHarness.store.periods[1].id,
            now: day(1)
        )
        let leadingItemsBefore = try fetch(PersistedMatrixItem.self, from: leadingHarness.context)
        let leadingTransitionCount = try fetch(PersistedMatrixTransition.self, from: leadingHarness.context).count
        var leadingExtension = leadingHarness.store.matrix!
        leadingExtension.startDate = day(-7)
        let leadingImpact = try leadingHarness.store.previewConfigurationChange(leadingExtension)
        precondition(leadingImpact == MatrixEditImpact())
        try leadingHarness.store.applyConfigurationChange(leadingExtension, now: day(2))
        precondition(leadingHarness.store.periods.dropFirst().map(\.id) == leadingOriginalIDs)
        let leadingItemsAfter = try fetch(PersistedMatrixItem.self, from: leadingHarness.context)
        precondition(leadingItemsAfter.map(\.id).sorted(by: uuidLess) == leadingItemsBefore.map(\.id).sorted(by: uuidLess))
        precondition(leadingItemsAfter.first(where: { $0.id == firstLeadingItemID })?.currentPeriodId == leadingItemsBefore.first(where: { $0.id == firstLeadingItemID })?.currentPeriodId)
        precondition(leadingItemsAfter.allSatisfy { item in
            leadingItemsBefore.first(where: { $0.id == item.id })?.currentPeriodId == item.currentPeriodId
                && leadingItemsBefore.first(where: { $0.id == item.id })?.placementStartDate == item.placementStartDate
                && leadingItemsBefore.first(where: { $0.id == item.id })?.placementEndDateExclusive == item.placementEndDateExclusive
        })
        let leadingTransitionsAfter = try fetch(PersistedMatrixTransition.self, from: leadingHarness.context).count
        precondition(leadingTransitionsAfter == leadingTransitionCount)

        let trailingHarness = try configuredHarness()
        let trailingOriginalPeriods = trailingHarness.store.periods
        let trailingOriginalIDs = trailingOriginalPeriods.map(\.id)
        let trailingSourcePeriod = trailingOriginalPeriods[0]
        let trailingOriginalEnd = trailingOriginalPeriods.last!.endDateExclusive
        let trailingExpectedEnd = Calendar.current.startOfDay(for: day(21))
        let trailingItemID = try createOneItem(in: trailingHarness, title: "Keep trailing placement")
        let trailingItemBefore = try only(fetch(PersistedMatrixItem.self, from: trailingHarness.context))
        // Snapshot values, not the mutable SwiftData model, before applying the edit.
        let trailingPlacementID = trailingItemBefore.currentPeriodId
        let trailingPlacementStart = trailingItemBefore.placementStartDate
        let trailingPlacementEnd = trailingItemBefore.placementEndDateExclusive
        precondition(trailingItemBefore.id == trailingItemID)
        precondition(trailingPlacementID == trailingSourcePeriod.id)
        precondition(trailingPlacementStart == trailingSourcePeriod.startDate)
        precondition(trailingPlacementEnd == trailingSourcePeriod.endDateExclusive)
        let trailingTransitionCount = try fetch(PersistedMatrixTransition.self, from: trailingHarness.context).count
        var trailingExtension = trailingHarness.store.matrix!
        trailingExtension.endDateExclusive = day(21)
        let trailingImpact = try trailingHarness.store.previewConfigurationChange(trailingExtension)
        precondition(trailingImpact.movedItemCount == 0)
        precondition(trailingImpact.needsPlacementItemCount == 0)
        try trailingHarness.store.applyConfigurationChange(trailingExtension, now: day(2))
        precondition(trailingHarness.store.periods.count == trailingOriginalIDs.count + 1)
        precondition(trailingHarness.store.periods.prefix(trailingOriginalIDs.count).map(\.id) == trailingOriginalIDs)
        precondition(trailingHarness.store.periods.last?.startDate == trailingOriginalEnd)
        precondition(trailingHarness.store.periods.last?.endDateExclusive == trailingExpectedEnd)
        let trailingVerification = ModelContext(trailingHarness.container)
        let trailingItemAfter = try only(fetch(PersistedMatrixItem.self, from: trailingVerification))
        precondition(trailingItemAfter.id == trailingItemID)
        precondition(trailingItemAfter.currentPeriodId == trailingPlacementID)
        precondition(trailingItemAfter.placementStartDate == trailingPlacementStart)
        precondition(trailingItemAfter.placementEndDateExclusive == trailingPlacementEnd)
        let trailingTransitionsAfter = try fetch(PersistedMatrixTransition.self, from: trailingVerification).count
        precondition(trailingTransitionsAfter == trailingTransitionCount)
    }

    private static func generatedCustomTitlesPersistAcrossExtensionAndRefresh() throws {
        let harness = try configuredHarness()
        let originalIDs = harness.store.periods.map(\.id)
        var titled = harness.store.matrix!
        titled.periods[0].title = "Orientation"
        titled.periods[1].title = "Field Work"
        try harness.store.applyConfigurationChange(titled, now: day(1))
        precondition(harness.store.periods.map(\.id) == originalIDs)
        precondition(harness.store.periods.map(\.title) == ["Orientation", "Field Work"])

        var extended = harness.store.matrix!
        extended.endDateExclusive = day(21)
        try harness.store.applyConfigurationChange(extended, now: day(2))
        precondition(Array(harness.store.periods.prefix(2)).map(\.id) == originalIDs)
        precondition(harness.store.periods.map(\.title) == ["Orientation", "Field Work", "Week 3"])

        harness.store.refresh(now: day(2))
        precondition(Array(harness.store.periods.prefix(2)).map(\.id) == originalIDs)
        precondition(harness.store.periods.map(\.title) == ["Orientation", "Field Work", "Week 3"])
    }

    private static func editImpactCountsRowMovesAndNewlyUnplacedOnly() throws {
        let rowMoveHarness = try customConfiguredHarness()
        _ = try createOneItem(in: rowMoveHarness, title: "Move rows")
        let existingRow = rowMoveHarness.store.rows[0]
        var replacement = rowMoveHarness.store.matrix!
        replacement.rows = [
            row(
                id: id(309),
                matrixID: replacement.matrixID,
                categoryID: existingRow.lifeCategoryID,
                order: 0
            ),
        ]
        let rowImpact = try rowMoveHarness.store.previewConfigurationChange(replacement)
        precondition(rowImpact == MatrixEditImpact(movedItemCount: 1, needsPlacementItemCount: 0))

        let unplacedHarness = try customConfiguredHarness()
        _ = try createOneItem(in: unplacedHarness, title: "Already unplaced")
        var withoutRows = unplacedHarness.store.matrix!
        withoutRows.rows = []
        try unplacedHarness.store.applyConfigurationChange(withoutRows, now: day(2))
        let unchangedImpact = try unplacedHarness.store.previewConfigurationChange(
            unplacedHarness.store.matrix!
        )
        precondition(unchangedImpact == MatrixEditImpact())
    }

    private static func importedRefreshRepairsStateAndDeduplicatesHistory() throws {
        let harness = try customConfiguredHarness()
        let itemID = try createOneItem(in: harness, title: "Imported conflict")
        let matrixID = harness.store.matrix!.matrixID
        let period = harness.store.periods[0]

        let firstIncomingContext = ModelContext(harness.container)
        firstIncomingContext.autosaveEnabled = false
        firstIncomingContext.insert(PersistedMatrixTransition(
            id: id(201),
            matrixId: matrixID,
            itemId: itemID,
            fromPeriodId: period.id,
            toPeriodId: period.id,
            reason: .manualMigration,
            resultingStatus: .planned,
            idempotencyKey: "older-imported-planned",
            occurredAt: day(2)
        ))
        for transitionID in [id(202), id(203)] {
            firstIncomingContext.insert(PersistedMatrixTransition(
                id: transitionID,
                matrixId: matrixID,
                itemId: itemID,
                fromPeriodId: period.id,
                toPeriodId: period.id,
                reason: .completed,
                resultingStatus: .completed,
                idempotencyKey: "repeated-imported-completion",
                occurredAt: day(3)
            ))
        }
        try firstIncomingContext.save()

        harness.store.refresh(now: day(3))

        var verification = ModelContext(harness.container)
        var item = try only(fetch(PersistedMatrixItem.self, from: verification))
        var transitions = try fetch(PersistedMatrixTransition.self, from: verification)
        precondition(item.status == .completed)
        precondition(item.completedAt == day(3))
        precondition(
            transitions.filter { $0.idempotencyKey == "repeated-imported-completion" }.count == 1
        )

        let secondIncomingContext = ModelContext(harness.container)
        secondIncomingContext.autosaveEnabled = false
        secondIncomingContext.insert(PersistedMatrixTransition(
            id: id(204),
            matrixId: matrixID,
            itemId: itemID,
            fromPeriodId: period.id,
            toPeriodId: period.id,
            reason: .reopened,
            resultingStatus: .planned,
            idempotencyKey: "later-explicit-reopen",
            occurredAt: day(4)
        ))
        try secondIncomingContext.save()

        harness.store.refresh(now: day(4))

        verification = ModelContext(harness.container)
        item = try only(fetch(PersistedMatrixItem.self, from: verification))
        transitions = try fetch(PersistedMatrixTransition.self, from: verification)
        precondition(item.status == .planned)
        precondition(item.completedAt == nil)
        precondition(
            transitions.filter { $0.idempotencyKey == "repeated-imported-completion" }.count == 1
        )
    }

    private static func longInactiveRefreshMovesEveryItemOnceToSuppliedCurrentPeriod() throws {
        let harness = try makeHarness()
        let matrixID = id(210)
        let periods = [
            period(id: id(211), title: "Old 1", start: 0, end: 7, order: 0),
            period(id: id(212), title: "Old 2", start: 7, end: 14, order: 1),
            period(id: id(213), title: "Missed", start: 14, end: 21, order: 2),
            period(id: id(214), title: "Current", start: 21, end: 28, order: 3),
        ]
        let draft = MatrixConfigurationDraft(
            matrixID: matrixID,
            name: "Long inactive",
            startDate: day(0),
            endDateExclusive: day(28),
            periodGenerationMode: .custom,
            rows: [row(id: id(215), matrixID: matrixID, categoryID: id(216), order: 0)],
            periods: periods
        )
        try harness.store.createMatrix(from: draft, now: day(0))
        try harness.store.createItem(
            title: "Planned from first",
            note: "",
            rowID: id(215),
            periodID: id(211),
            now: day(1)
        )
        try harness.store.createItem(
            title: "Catch Up from second",
            note: "",
            rowID: id(215),
            periodID: id(212),
            now: day(8)
        )
        let catchUpItem = try fetch(PersistedMatrixItem.self, from: harness.context)
            .first { $0.title == "Catch Up from second" }!
        catchUpItem.status = .catchUp
        try harness.context.save()

        harness.store.refresh(now: day(24))
        let firstRefreshItems = try fetch(PersistedMatrixItem.self, from: harness.context)
        let firstRefreshTransitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(firstRefreshItems.count == 2)
        precondition(firstRefreshItems.allSatisfy { $0.currentPeriodId == id(214) })
        precondition(firstRefreshItems.allSatisfy { $0.status == .catchUp })
        precondition(firstRefreshTransitions.filter { $0.reason == .automaticCatchUp }.count == 2)

        harness.store.refresh(now: day(24))
        let secondRefreshItems = try fetch(PersistedMatrixItem.self, from: harness.context)
        let secondRefreshTransitions = try fetch(PersistedMatrixTransition.self, from: harness.context)
        precondition(secondRefreshItems.allSatisfy { $0.currentPeriodId == id(214) })
        precondition(secondRefreshTransitions.count == firstRefreshTransitions.count)
        precondition(secondRefreshTransitions.filter { $0.reason == .automaticCatchUp }.count == 2)
    }

    private static func noOpRefreshLeavesMatrixViewReadsUntouched() throws {
        let harness = try customConfiguredHarness()
        _ = try createOneItem(in: harness, title: "Settled")
        harness.store.refresh(now: day(3))
        let store = harness.store
        func matrixViewReads() {
            _ = store.matrix; _ = store.hasLoaded; _ = store.lastRefreshError
            _ = store.conflictState; _ = store.rows; _ = store.periods; _ = store.items
            _ = store.configurationRevision; _ = store.itemRevision; _ = store.changedItemIDs
        }
        let quiet = MatrixStoreChangeCounter()
        withObservationTracking(matrixViewReads) { quiet.value += 1 }
        store.refresh(now: day(3))
        precondition(quiet.value == 0, "a refresh that changes nothing must not invalidate MatrixView")
        let loud = MatrixStoreChangeCounter()
        withObservationTracking(matrixViewReads) { loud.value += 1 }
        try store.createItem(title: "Second", note: "", rowID: store.rows[0].id, periodID: store.periods[0].id, now: day(3))
        precondition(loud.value == 1, "a real item change must still invalidate MatrixView")
    }

    private static func failedRefreshPreservesPublishedSnapshotAndReportsError() throws {
        let probe = MatrixStoreSaveProbe()
        let harness = try customConfiguredHarness(saveAction: probe.save)
        let itemID = try createOneItem(in: harness, title: "Cached item")
        let cachedMatrix = harness.store.matrix
        let cachedPeriods = harness.store.periods
        let cachedRows = harness.store.rows
        let cachedItems = harness.store.items
        let cachedConfigurationRevision = harness.store.configurationRevision
        let matrixChanges = MatrixStoreChangeCounter()
        withObservationTracking {
            _ = harness.store.matrix
        } onChange: {
            matrixChanges.value += 1
        }

        harness.context.insert(PersistedMatrixTransition(
            matrixId: harness.store.matrix!.matrixID,
            itemId: itemID,
            fromPeriodId: harness.store.periods[0].id,
            toPeriodId: harness.store.periods[0].id,
            reason: .completed,
            resultingStatus: .completed,
            idempotencyKey: "refresh-save-failure",
            occurredAt: day(3)
        ))
        try harness.context.save()
        probe.shouldFail = true

        harness.store.refresh(now: day(3))

        precondition(harness.store.matrix == cachedMatrix)
        precondition(harness.store.periods == cachedPeriods)
        precondition(harness.store.rows == cachedRows)
        precondition(harness.store.items == cachedItems)
        // A failed refresh must never publish a transient nil (or any other)
        // matrix: Observation reports the first changed assignment.
        precondition(matrixChanges.value == 0)
        precondition(harness.store.configurationRevision == cachedConfigurationRevision)
        precondition(harness.store.lastRefreshError != nil)
    }

    private static func importedStructureConflictsAreSurfacedAndRepairable() throws {
        let harness = try customConfiguredHarness()
        let matrixID = harness.store.matrix!.matrixID
        let originalRow = harness.store.rows[0]
        let originalPeriods = harness.store.periods
        let itemID = try createOneItem(in: harness, title: "Preserve me")

        let incoming = ModelContext(harness.container)
        incoming.autosaveEnabled = false
        let duplicateCategoryRowID = id(301)
        let wrongCategoryRowID = id(302)
        incoming.insert(PersistedMatrixRow(
            id: duplicateCategoryRowID,
            matrixId: matrixID,
            name: "Concurrent duplicate",
            lifeCategoryId: originalRow.lifeCategoryID,
            sortOrder: 1,
            createdAt: day(2),
            updatedAt: day(2)
        ))
        incoming.insert(PersistedMatrixRow(
            id: wrongCategoryRowID,
            matrixId: matrixID,
            name: "Wrong category",
            lifeCategoryId: id(303),
            sortOrder: 2,
            createdAt: day(2),
            updatedAt: day(2)
        ))
        incoming.insert(PersistedMatrixPeriod(
            id: id(304),
            matrixId: matrixID,
            title: "Concurrent overlap",
            startDate: day(3),
            endDateExclusive: day(10),
            sortOrder: 2,
            createdAt: day(2),
            updatedAt: day(2)
        ))
        let incomingItem = try fetch(PersistedMatrixItem.self, from: incoming)
            .first { $0.id == itemID }!
        incomingItem.rowId = wrongCategoryRowID
        incomingItem.updatedAt = day(2)
        try incoming.save()

        harness.store.refresh(now: day(4))

        let conflict = try require(harness.store.conflictState)
        precondition(conflict.duplicateCategoryIDs.isEmpty)
        precondition(Set(conflict.overlappingPeriodIDs) == Set([originalPeriods[0].id, originalPeriods[1].id, id(304)]))
        precondition(conflict.staleItemIDs == [itemID])
        precondition(conflict.requiresMatrixEdit)
        precondition(harness.store.items.count == 1)
        precondition(harness.store.items[0].id == itemID)
        precondition(harness.store.items[0].rowID == nil)
        precondition(harness.store.items[0].status == .needsPlacement)

        var repair = harness.store.matrix!
        repair.periodGenerationMode = .custom
        repair.rows = [originalRow]
        repair.periods = originalPeriods
        try harness.store.applyConfigurationChange(repair, now: day(5))

        precondition(harness.store.conflictState == nil)
        precondition(harness.store.items.count == 1)
        precondition(harness.store.items[0].id == itemID)
        precondition(harness.store.items[0].rowID == originalRow.id)
        precondition(harness.store.items[0].status == .planned)
    }

    private static func concurrentMatrixRootsConsolidateWithoutDataLoss() throws {
        let harness = try customConfiguredHarness()
        let canonicalMatrixID = harness.store.matrix!.matrixID
        let canonicalItemID = try createOneItem(in: harness, title: "Canonical item")
        let concurrentMatrixID = id(320)
        let concurrentRowID = id(321)
        let concurrentCategoryID = id(322)
        let concurrentPeriodID = id(323)
        let concurrentItemID = id(324)

        let incoming = ModelContext(harness.container)
        incoming.autosaveEnabled = false
        incoming.insert(PersistedMatrix(
            id: concurrentMatrixID,
            name: "Concurrent first run",
            startDate: day(14),
            endDateExclusive: day(28),
            periodGenerationMode: .custom,
            createdAt: day(1),
            updatedAt: day(1)
        ))
        incoming.insert(PersistedMatrixRow(
            id: concurrentRowID,
            matrixId: concurrentMatrixID,
            name: "Imported row",
            lifeCategoryId: concurrentCategoryID,
            sortOrder: 1,
            createdAt: day(1),
            updatedAt: day(1)
        ))
        incoming.insert(PersistedMatrixPeriod(
            id: concurrentPeriodID,
            matrixId: concurrentMatrixID,
            title: "Imported period",
            startDate: day(14),
            endDateExclusive: day(28),
            sortOrder: 2,
            createdAt: day(1),
            updatedAt: day(1)
        ))
        incoming.insert(PersistedMatrixItem(
            id: concurrentItemID,
            matrixId: concurrentMatrixID,
            rowId: concurrentRowID,
            lifeCategoryId: concurrentCategoryID,
            currentPeriodId: concurrentPeriodID,
            originalPeriodId: concurrentPeriodID,
            placementStartDate: day(14),
            placementEndDateExclusive: day(28),
            title: "Imported item",
            status: .planned,
            createdAt: day(1),
            updatedAt: day(1)
        ))
        incoming.insert(PersistedMatrixTransition(
            id: id(325),
            matrixId: concurrentMatrixID,
            itemId: concurrentItemID,
            toPeriodId: concurrentPeriodID,
            reason: .created,
            resultingStatus: .planned,
            occurredAt: day(1)
        ))
        try incoming.save()

        harness.store.refresh(now: day(4))

        let verification = ModelContext(harness.container)
        let matrices = try fetch(PersistedMatrix.self, from: verification)
        let items = try fetch(PersistedMatrixItem.self, from: verification)
        let transitions = try fetch(PersistedMatrixTransition.self, from: verification)
        precondition(matrices.count == 1)
        precondition(matrices[0].id == canonicalMatrixID)
        precondition(Set(items.map(\.id)) == Set([canonicalItemID, concurrentItemID]))
        precondition(items.allSatisfy { $0.matrixId == canonicalMatrixID })
        precondition(transitions.allSatisfy { $0.matrixId == canonicalMatrixID })
        precondition(Set(harness.store.items.map(\.id)) == Set([canonicalItemID, concurrentItemID]))
        let conflict = try require(harness.store.conflictState)
        precondition(conflict.recoveredConcurrentMatrixCount == 1)
    }

    private static func completionReversalRestoresCapturedPriorStatusAcrossRefresh() throws {
        let harness = try configuredHarness()
        let itemID = try createOneItem(in: harness, title: "Keep Catch Up")
        harness.store.refresh(now: day(8))
        precondition(harness.store.items[0].status == .catchUp)

        try harness.store.setItemCompleted(id: itemID, isCompleted: true, now: day(9))
        try harness.store.setItemCompleted(
            id: itemID,
            isCompleted: false,
            restoringPriorStatus: .catchUp,
            now: day(10)
        )

        var item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.status == .catchUp)
        let reopened = try fetch(PersistedMatrixTransition.self, from: harness.context)
            .filter { $0.reason == .reopened }
        precondition(reopened.count == 1)
        precondition(reopened[0].resultingStatus == .catchUp)

        item.status = .planned
        item.updatedAt = day(11)
        try harness.context.save()
        harness.store.refresh(now: day(11))

        item = try only(fetch(PersistedMatrixItem.self, from: harness.context))
        precondition(item.status == .catchUp)
        precondition(item.completedAt == nil)
        precondition(harness.store.items[0].status == .catchUp)
    }

    private static func importedMissingPeriodBecomesNeedsPlacementOnce() throws {
        let harness = try customConfiguredHarness()
        let itemID = try createOneItem(in: harness, title: "Imported without Period")

        let incoming = ModelContext(harness.container)
        incoming.autosaveEnabled = false
        let imported = try require(
            try fetch(PersistedMatrixItem.self, from: incoming).first { $0.id == itemID }
        )
        imported.currentPeriodId = nil
        imported.placementStartDate = nil
        imported.placementEndDateExclusive = nil
        imported.status = .planned
        imported.updatedAt = day(2)
        try incoming.save()

        harness.store.refresh(now: day(4))

        var repaired = try require(
            try fetch(PersistedMatrixItem.self, from: harness.context).first { $0.id == itemID }
        )
        precondition(repaired.status == .needsPlacement)
        precondition(repaired.needsPlacementReason == .missingPeriod)
        let firstUpdatedAt = repaired.updatedAt
        let firstRemaps = try fetch(PersistedMatrixTransition.self, from: harness.context)
            .filter { $0.itemId == itemID && $0.reason == .structuralRemap }
        precondition(firstRemaps.count == 1)

        harness.store.refresh(now: day(5))

        repaired = try require(
            try fetch(PersistedMatrixItem.self, from: harness.context).first { $0.id == itemID }
        )
        let secondRemaps = try fetch(PersistedMatrixTransition.self, from: harness.context)
            .filter { $0.itemId == itemID && $0.reason == .structuralRemap }
        precondition(repaired.updatedAt == firstUpdatedAt)
        precondition(secondRemaps.count == 1)
    }

    private static func skippedItemIgnoresLaterReopenedTransition() throws {
        let harness = try configuredHarness()
        let itemID = try createOneItem(in: harness, title: "Do not revive")
        try harness.store.skipItem(id: itemID, now: day(2))

        let incoming = ModelContext(harness.container)
        incoming.autosaveEnabled = false
        let imported = try require(
            try fetch(PersistedMatrixItem.self, from: incoming).first { $0.id == itemID }
        )
        incoming.insert(PersistedMatrixTransition(
            matrixId: imported.matrixId,
            itemId: imported.id,
            fromPeriodId: imported.currentPeriodId,
            toPeriodId: imported.currentPeriodId,
            reason: .reopened,
            resultingStatus: .planned,
            idempotencyKey: "stale-reopen-after-skip",
            occurredAt: day(3)
        ))
        try incoming.save()

        harness.store.refresh(now: day(4))

        let item = try require(
            try fetch(PersistedMatrixItem.self, from: harness.context).first { $0.id == itemID }
        )
        precondition(item.status == .skipped)
        precondition(item.completedAt == nil)
    }

    private static func storePublishesOnlyChangedItemIDs() throws {
        let harness = try configuredHarness()
        let firstID = try createOneItem(in: harness, title: "Changed")
        let secondID = try createOneItem(in: harness, title: "Unchanged")

        try harness.store.setItemCompleted(id: firstID, isCompleted: true, now: day(2))

        precondition(harness.store.changedItemIDs == [firstID])
        precondition(!harness.store.changedItemIDs.contains(secondID))
    }

    private static func structuralRemapPreservesTerminalStatusImmediatelyAndAfterRefresh() throws {
        let harness = try customConfiguredHarness()
        let completedID = try createOneItem(in: harness, title: "Completed terminal")
        let skippedID = try createOneItem(in: harness, title: "Skipped terminal")
        try harness.store.setItemCompleted(id: completedID, isCompleted: true, now: day(2))
        try harness.store.skipItem(id: skippedID, now: day(2))

        var draft = harness.store.matrix!
        draft.periodGenerationMode = .custom
        draft.rows = []
        draft.periods = []
        try harness.store.applyConfigurationChange(draft, now: day(3))

        var immediate = Dictionary(uniqueKeysWithValues: harness.store.items.map { ($0.id, $0) })
        precondition(immediate[completedID]?.status == .completed)
        precondition(immediate[completedID]?.completedAt == day(2))
        precondition(immediate[skippedID]?.status == .skipped)
        precondition(immediate[skippedID]?.completedAt == nil)
        precondition(immediate.values.allSatisfy { $0.rowID == nil && $0.currentPeriodID == nil })

        harness.store.refresh(now: day(4))

        immediate = Dictionary(uniqueKeysWithValues: harness.store.items.map { ($0.id, $0) })
        precondition(immediate[completedID]?.status == .completed)
        precondition(immediate[completedID]?.completedAt == day(2))
        precondition(immediate[skippedID]?.status == .skipped)
        precondition(immediate[skippedID]?.completedAt == nil)
        precondition(immediate.values.allSatisfy { $0.rowID == nil && $0.currentPeriodID == nil })
    }

    private static func makeHarness(
        saveAction: ((ModelContext) throws -> Void)? = nil
    ) throws -> Harness {
        let schema = Schema([
            PersistedMatrix.self,
            PersistedMatrixPeriod.self,
            PersistedMatrixRow.self,
            PersistedMatrixItem.self,
            PersistedMatrixTransition.self,
            MatrixStoreTestCategory.self,
            MatrixStoreTestDDL.self,
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext
        let store: MatrixStore
        if let saveAction {
            store = MatrixStore(modelContext: context, saveAction: saveAction)
        } else {
            store = MatrixStore(modelContext: context)
        }
        return Harness(container: container, context: context, store: store)
    }

    private static func configuredHarness() throws -> Harness {
        let harness = try makeHarness()
        try harness.store.createMatrix(from: weeklyDraft(rowCount: 1), now: day(0))
        return harness
    }

    private static func customConfiguredHarness(
        saveAction: ((ModelContext) throws -> Void)? = nil
    ) throws -> Harness {
        let harness = try makeHarness(saveAction: saveAction)
        let matrixID = id(90)
        let periods = [
            period(id: id(92), title: "First", start: 0, end: 7, order: 0),
            period(id: id(93), title: "Second", start: 7, end: 14, order: 1),
        ]
        let draft = MatrixConfigurationDraft(
            matrixID: matrixID,
            name: "Custom",
            startDate: day(0),
            endDateExclusive: day(14),
            periodGenerationMode: .custom,
            rows: [row(id: id(94), matrixID: matrixID, categoryID: id(95), order: 0)],
            periods: periods
        )
        try harness.store.createMatrix(from: draft, now: day(0))
        return harness
    }

    private static func relativeConfiguredHarness(matrixID: UUID) throws -> Harness {
        let harness = try makeHarness()
        try harness.store.createMatrix(
            from: relativeDraft(matrixID: matrixID),
            now: Date.now.addingTimeInterval(-14 * 86_400)
        )
        return harness
    }

    private static func relativeDraft(matrixID: UUID) -> MatrixConfigurationDraft {
        let now = Date.now
        let start = now.addingTimeInterval(-14 * 86_400)
        let middle = now.addingTimeInterval(-7 * 86_400)
        let end = now.addingTimeInterval(7 * 86_400)
        return MatrixConfigurationDraft(
            matrixID: matrixID,
            name: "Relative",
            startDate: start,
            endDateExclusive: end,
            periodGenerationMode: .custom,
            rows: [row(id: UUID(), matrixID: matrixID, categoryID: UUID(), order: 0)],
            periods: [
                MatrixPeriodSnapshot(
                    id: UUID(),
                    title: "Expired",
                    startDate: start,
                    endDateExclusive: middle,
                    sortOrder: 0
                ),
                MatrixPeriodSnapshot(
                    id: UUID(),
                    title: "Current",
                    startDate: middle,
                    endDateExclusive: end,
                    sortOrder: 1
                ),
            ]
        )
    }

    private static func createOneRelativeItem(
        in harness: Harness,
        title: String
    ) throws -> UUID {
        let creationDate = Date.now.addingTimeInterval(-10 * 86_400)
        try harness.store.createItem(
            title: title,
            note: "",
            rowID: harness.store.rows[0].id,
            periodID: harness.store.periods[0].id,
            now: creationDate
        )
        return harness.store.items.first(where: { $0.title == title })!.id
    }

    private static func createOneItem(
        in harness: Harness,
        title: String = "Item"
    ) throws -> UUID {
        try harness.store.createItem(
            title: title,
            note: "",
            rowID: harness.store.rows[0].id,
            periodID: harness.store.periods[0].id,
            now: day(1)
        )
        return harness.store.items.first(where: { $0.title == title })!.id
    }

    private static func weeklyDraft(
        matrixID: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        rowCount: Int,
        name: String = "Semester"
    ) -> MatrixConfigurationDraft {
        let rows = (0..<rowCount).map { index in
            row(
                id: id(2 + index),
                matrixID: matrixID,
                categoryID: id(20 + index),
                order: index
            )
        }
        return MatrixConfigurationDraft(
            matrixID: matrixID,
            name: name,
            startDate: day(0),
            endDateExclusive: day(14),
            periodGenerationMode: .weekly,
            rows: rows
        )
    }

    private static func row(
        id: UUID,
        matrixID: UUID,
        categoryID: UUID,
        order: Int
    ) -> MatrixRowSnapshot {
        MatrixRowSnapshot(
            id: id,
            matrixID: matrixID,
            name: "Row \(order + 1)",
            lifeCategoryID: categoryID,
            sortOrder: order
        )
    }

    private static func period(
        id: UUID,
        title: String,
        start: Int,
        end: Int,
        order: Int
    ) -> MatrixPeriodSnapshot {
        MatrixPeriodSnapshot(
            id: id,
            title: title,
            startDate: day(start),
            endDateExclusive: day(end),
            sortOrder: order
        )
    }

    private static func persistedItemValues(
        in context: ModelContext
    ) throws -> [MatrixItemSnapshot] {
        try fetch(PersistedMatrixItem.self, from: context)
            .map {
                MatrixItemSnapshot(
                    id: $0.id,
                    matrixID: $0.matrixId,
                    rowID: $0.rowId,
                    lifeCategoryID: $0.lifeCategoryId,
                    currentPeriodID: $0.currentPeriodId,
                    originalPeriodID: $0.originalPeriodId,
                    placementStartDate: $0.placementStartDate,
                    placementEndDateExclusive: $0.placementEndDateExclusive,
                    title: $0.title,
                    note: $0.note,
                    status: $0.status,
                    source: $0.source,
                    needsPlacementReason: $0.needsPlacementReason,
                    completedAt: $0.completedAt,
                    sortOrder: $0.sortOrder,
                    createdAt: $0.createdAt,
                    updatedAt: $0.updatedAt
                )
            }
            .sorted { uuidLess($0.id, $1.id) }
    }

    private static func fetch<T: PersistentModel>(
        _ type: T.Type,
        from context: ModelContext
    ) throws -> [T] {
        try context.fetch(FetchDescriptor<T>())
    }

    private static func only<T>(_ values: [T]) throws -> T {
        precondition(values.count == 1)
        return values[0]
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else {
            preconditionFailure("Expected a non-nil value")
        }
        return value
    }

    private static func day(_ value: Int) -> Date {
        Date(timeIntervalSince1970: 1_893_456_000 + TimeInterval(value * 86_400))
    }

    private static func id(_ value: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
    }

    private static func uuidLess(_ lhs: UUID, _ rhs: UUID) -> Bool {
        lhs.uuidString < rhs.uuidString
    }
}
