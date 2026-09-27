import Foundation
import SwiftData

@MainActor
@main
enum MatrixPersistenceTests {
    static func main() throws {
        let schema = Schema([
            PersistedMatrix.self,
            PersistedMatrixPeriod.self,
            PersistedMatrixRow.self,
            PersistedMatrixItem.self,
            PersistedMatrixTransition.self,
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true
        )
        let container = try ModelContainer(
            for: schema,
            configurations: [configuration]
        )

        let matrixID = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        let periodID = UUID(uuidString: "20000000-0000-0000-0000-000000000002")!
        let previousPeriodID = UUID(uuidString: "20000000-0000-0000-0000-000000000001")!
        let rowID = UUID(uuidString: "30000000-0000-0000-0000-000000000001")!
        let lifeCategoryID = UUID(uuidString: "40000000-0000-0000-0000-000000000001")!
        let itemID = UUID(uuidString: "50000000-0000-0000-0000-000000000001")!
        let transitionID = UUID(uuidString: "60000000-0000-0000-0000-000000000001")!
        let startDate = Date(timeIntervalSince1970: 1_800_000_000)
        let endDate = Date(timeIntervalSince1970: 1_800_604_800)
        let createdAt = Date(timeIntervalSince1970: 1_799_999_000)
        let updatedAt = Date(timeIntervalSince1970: 1_800_000_100)
        let completedAt = Date(timeIntervalSince1970: 1_800_000_200)
        let occurredAt = Date(timeIntervalSince1970: 1_800_000_300)

        let context = container.mainContext
        context.insert(PersistedMatrix(
            id: matrixID,
            name: "Semester Matrix",
            startDate: startDate,
            endDateExclusive: endDate,
            periodGenerationMode: .fixedDays(5),
            createdAt: createdAt,
            updatedAt: updatedAt
        ))
        context.insert(PersistedMatrixPeriod(
            id: periodID,
            matrixId: matrixID,
            title: "Week 1",
            startDate: startDate,
            endDateExclusive: endDate,
            sortOrder: 7,
            createdAt: createdAt,
            updatedAt: updatedAt
        ))
        context.insert(PersistedMatrixRow(
            id: rowID,
            matrixId: matrixID,
            name: "Study",
            lifeCategoryId: lifeCategoryID,
            sortOrder: 3,
            createdAt: createdAt,
            updatedAt: updatedAt
        ))
        context.insert(PersistedMatrixItem(
            id: itemID,
            matrixId: matrixID,
            rowId: rowID,
            lifeCategoryId: lifeCategoryID,
            currentPeriodId: periodID,
            originalPeriodId: previousPeriodID,
            placementStartDate: startDate,
            placementEndDateExclusive: endDate,
            title: "Finish report",
            note: "Draft and revise",
            status: .completed,
            source: .session,
            needsPlacementReason: .missingPeriod,
            completedAt: completedAt,
            sortOrder: 2.5,
            createdAt: createdAt,
            updatedAt: updatedAt
        ))
        context.insert(PersistedMatrixTransition(
            id: transitionID,
            matrixId: matrixID,
            itemId: itemID,
            fromPeriodId: previousPeriodID,
            toPeriodId: periodID,
            reason: .automaticCatchUp,
            resultingStatus: .catchUp,
            idempotencyKey: "rollover-item-period",
            occurredAt: occurredAt
        ))
        try context.save()

        let verification = ModelContext(container)
        let matrices = try verification.fetch(FetchDescriptor<PersistedMatrix>())
        let periods = try verification.fetch(FetchDescriptor<PersistedMatrixPeriod>())
        let rows = try verification.fetch(FetchDescriptor<PersistedMatrixRow>())
        let items = try verification.fetch(FetchDescriptor<PersistedMatrixItem>())
        let transitions = try verification.fetch(FetchDescriptor<PersistedMatrixTransition>())

        precondition(matrices.count == 1)
        precondition(matrices[0].id == matrixID)
        precondition(matrices[0].name == "Semester Matrix")
        precondition(matrices[0].startDate == startDate)
        precondition(matrices[0].endDateExclusive == endDate)
        precondition(matrices[0].periodGenerationModeRawValue == "fixedDays")
        precondition(matrices[0].periodFixedDayCount == 5)
        precondition(matrices[0].periodGenerationMode == .fixedDays(5))
        precondition(matrices[0].createdAt == createdAt)
        precondition(matrices[0].updatedAt == updatedAt)

        precondition(periods.count == 1)
        precondition(periods[0].id == periodID)
        precondition(periods[0].matrixId == matrixID)
        precondition(periods[0].title == "Week 1")
        precondition(periods[0].startDate == startDate)
        precondition(periods[0].endDateExclusive == endDate)
        precondition(periods[0].sortOrder == 7)
        precondition(periods[0].createdAt == createdAt)
        precondition(periods[0].updatedAt == updatedAt)

        precondition(rows.count == 1)
        precondition(rows[0].id == rowID)
        precondition(rows[0].matrixId == matrixID)
        precondition(rows[0].name == "Study")
        precondition(rows[0].lifeCategoryId == lifeCategoryID)
        precondition(rows[0].sortOrder == 3)
        precondition(rows[0].createdAt == createdAt)
        precondition(rows[0].updatedAt == updatedAt)

        precondition(items.count == 1)
        precondition(items[0].id == itemID)
        precondition(items[0].matrixId == matrixID)
        precondition(items[0].rowId == rowID)
        precondition(items[0].lifeCategoryId == lifeCategoryID)
        precondition(items[0].currentPeriodId == periodID)
        precondition(items[0].originalPeriodId == previousPeriodID)
        precondition(items[0].placementStartDate == startDate)
        precondition(items[0].placementEndDateExclusive == endDate)
        precondition(items[0].title == "Finish report")
        precondition(items[0].note == "Draft and revise")
        precondition(items[0].statusRawValue == MatrixItemStatus.completed.rawValue)
        precondition(items[0].status == .completed)
        precondition(items[0].sourceRawValue == MatrixItemSource.session.rawValue)
        precondition(items[0].source == .session)
        precondition(
            items[0].needsPlacementReasonRawValue
                == MatrixNeedsPlacementReason.missingPeriod.rawValue
        )
        precondition(items[0].needsPlacementReason == .missingPeriod)
        precondition(items[0].completedAt == completedAt)
        precondition(items[0].sortOrder == 2.5)
        precondition(items[0].createdAt == createdAt)
        precondition(items[0].updatedAt == updatedAt)

        precondition(transitions.count == 1)
        precondition(transitions[0].id == transitionID)
        precondition(transitions[0].matrixId == matrixID)
        precondition(transitions[0].itemId == itemID)
        precondition(transitions[0].fromPeriodId == previousPeriodID)
        precondition(transitions[0].toPeriodId == periodID)
        precondition(
            transitions[0].reasonRawValue
                == MatrixTransitionReason.automaticCatchUp.rawValue
        )
        precondition(transitions[0].reason == .automaticCatchUp)
        precondition(
            transitions[0].resultingStatusRawValue
                == MatrixItemStatus.catchUp.rawValue
        )
        precondition(transitions[0].resultingStatus == .catchUp)
        precondition(transitions[0].idempotencyKey == "rollover-item-period")
        precondition(transitions[0].occurredAt == occurredAt)

        let fallback = PersistedMatrix(periodGenerationMode: .weekly)
        fallback.periodGenerationModeRawValue = "fixedDays"
        fallback.periodFixedDayCount = 0
        precondition(fallback.periodGenerationMode == .fixedDays(1))
        precondition(fallback.periodFixedDayCount == 0)

        try verifyGenerationModeRoundTrips(in: container)
        verifyRecoveryDeduplicationSourceContract()
    }

    private static func verifyGenerationModeRoundTrips(in container: ModelContainer) throws {
        let modes: [MatrixPeriodGenerationMode] = [.weekly, .fixedDays(9), .custom]
        let context = ModelContext(container)
        for (index, mode) in modes.enumerated() {
            context.insert(PersistedMatrix(
                id: UUID(),
                name: "Mode \(index)",
                startDate: Date(timeIntervalSince1970: 1_810_000_000),
                endDateExclusive: Date(timeIntervalSince1970: 1_810_604_800),
                periodGenerationMode: mode
            ))
        }
        try context.save()

        let recovered = try ModelContext(container)
            .fetch(FetchDescriptor<PersistedMatrix>())
            .filter { $0.name.hasPrefix("Mode ") }
            .sorted { $0.name < $1.name }
        precondition(recovered.map(\.periodGenerationMode) == modes)
    }

    private static func verifyRecoveryDeduplicationSourceContract() {
        let sourceURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("DayTimelineApp.swift")
        guard let source = try? String(contentsOf: sourceURL, encoding: .utf8) else {
            preconditionFailure("Unable to read DayTimelineApp.swift for recovery contract check")
        }

        requireOrderedMarkers(
            [
                "var seenMatrixIDs = Set(",
                "let sourceMatrices = try source.fetch",
                "for value in sourceMatrices where !seenMatrixIDs.contains(value.id) {",
                "let recoveredMatrix = PersistedMatrix(",
                "recoveredMatrix.periodGenerationModeRawValue = value.periodGenerationModeRawValue",
                "recoveredMatrix.periodFixedDayCount = value.periodFixedDayCount",
                "destination.insert(recoveredMatrix)",
                "seenMatrixIDs.insert(value.id)",
                "report.insertedMatrices += 1",
            ],
            in: source,
            contract: "matrix recovery"
        )
        requireOrderedMarkers(
            [
                "var seenMatrixPeriodIDs = Set(",
                "let sourceMatrixPeriods = try source.fetch",
                "for value in sourceMatrixPeriods where !seenMatrixPeriodIDs.contains(value.id) {",
                "destination.insert(PersistedMatrixPeriod(",
                "seenMatrixPeriodIDs.insert(value.id)",
                "report.insertedMatrixPeriods += 1",
            ],
            in: source,
            contract: "matrix period recovery"
        )
        requireOrderedMarkers(
            [
                "var seenMatrixRowIDs = Set(",
                "let sourceMatrixRows = try source.fetch",
                "for value in sourceMatrixRows where !seenMatrixRowIDs.contains(value.id) {",
                "destination.insert(PersistedMatrixRow(",
                "seenMatrixRowIDs.insert(value.id)",
                "report.insertedMatrixRows += 1",
            ],
            in: source,
            contract: "matrix row recovery"
        )
        requireOrderedMarkers(
            [
                "var seenMatrixItemIDs = Set(",
                "let sourceMatrixItems = try source.fetch",
                "for value in sourceMatrixItems where !seenMatrixItemIDs.contains(value.id) {",
                "destination.insert(recoveredItem)",
                "seenMatrixItemIDs.insert(value.id)",
                "report.insertedMatrixItems += 1",
            ],
            in: source,
            contract: "matrix item recovery"
        )
        requireOrderedMarkers(
            [
                "var seenMatrixTransitionIDs = Set(",
                "let sourceMatrixTransitions = try source.fetch",
                "for value in sourceMatrixTransitions",
                "where !seenMatrixTransitionIDs.contains(value.id) {",
                "destination.insert(recoveredTransition)",
                "seenMatrixTransitionIDs.insert(value.id)",
                "report.insertedMatrixTransitions += 1",
            ],
            in: source,
            contract: "matrix transition recovery"
        )

        let duplicateID = UUID(uuidString: "70000000-0000-0000-0000-000000000001")!
        var seenIDs = Set<UUID>()
        var insertionCount = 0
        for id in [duplicateID, duplicateID] where !seenIDs.contains(id) {
            insertionCount += 1
            seenIDs.insert(id)
        }
        precondition(insertionCount == 1)
        precondition(seenIDs == [duplicateID])
    }

    private static func requireOrderedMarkers(
        _ markers: [String],
        in source: String,
        contract: String
    ) {
        var cursor = source.startIndex
        for marker in markers {
            guard let range = source.range(of: marker, range: cursor..<source.endIndex) else {
                preconditionFailure("Missing \(contract) marker: \(marker)")
            }
            cursor = range.upperBound
        }
    }
}
