import Foundation

enum MatrixItemStatus: String, Codable, CaseIterable, Sendable {
    case planned
    case catchUp
    case completed
    case skipped
    case needsPlacement
}

enum MatrixItemSource: String, Codable, Sendable {
    case manual
    case session
}

enum MatrixTransitionReason: String, Codable, Sendable {
    case created
    case automaticCatchUp
    case manualMigration
    case structuralRemap
    case completed
    case reopened
    case skipped
    case manuallyPlaced
}

enum MatrixNeedsPlacementReason: String, Codable, Sendable {
    case missingRow
    case missingPeriod
    case noCurrentPeriod
    case noOverlappingPeriod
}

enum MatrixPeriodGenerationMode: Hashable, Sendable {
    case weekly
    case fixedDays(Int)
    case custom
}

struct MatrixPeriodSnapshot: Identifiable, Hashable, Sendable, Codable {
    var id: UUID
    var title: String
    var startDate: Date
    var endDateExclusive: Date
    var sortOrder: Int
}

struct MatrixRowSnapshot: Identifiable, Hashable, Sendable, Codable {
    var id: UUID
    var matrixID: UUID
    var name: String
    var lifeCategoryID: UUID
    var sortOrder: Int
}

struct MatrixItemSnapshot: Identifiable, Hashable, Sendable, Codable {
    var id: UUID
    var matrixID: UUID
    var rowID: UUID?
    var lifeCategoryID: UUID
    var currentPeriodID: UUID?
    var originalPeriodID: UUID?
    var placementStartDate: Date?
    var placementEndDateExclusive: Date?
    var title: String
    var note: String
    var status: MatrixItemStatus
    var source: MatrixItemSource
    var needsPlacementReason: MatrixNeedsPlacementReason?
    var completedAt: Date?
    var sortOrder: Double
    var createdAt: Date
    var updatedAt: Date
}

struct MatrixConfigurationDraft: Identifiable, Hashable, Sendable {
    var matrixID: UUID
    var name: String
    var startDate: Date
    var endDateExclusive: Date
    var periodGenerationMode: MatrixPeriodGenerationMode
    var rows: [MatrixRowSnapshot]
    var periods: [MatrixPeriodSnapshot]
    var showPeriodDateRanges: Bool

    var id: UUID { matrixID }

    init(
        matrixID: UUID = UUID(),
        name: String = "",
        startDate: Date = .now,
        endDateExclusive: Date = .now,
        periodGenerationMode: MatrixPeriodGenerationMode = .weekly,
        rows: [MatrixRowSnapshot] = [],
        periods: [MatrixPeriodSnapshot] = [],
        showPeriodDateRanges: Bool = false
    ) {
        self.matrixID = matrixID
        self.name = name
        self.startDate = startDate
        self.endDateExclusive = endDateExclusive
        self.periodGenerationMode = periodGenerationMode
        self.rows = rows
        self.periods = periods
        self.showPeriodDateRanges = showPeriodDateRanges
    }
}

struct MatrixEditImpact: Hashable, Sendable {
    var movedItemCount: Int
    var needsPlacementItemCount: Int

    init(movedItemCount: Int = 0, needsPlacementItemCount: Int = 0) {
        self.movedItemCount = movedItemCount
        self.needsPlacementItemCount = needsPlacementItemCount
    }
}

struct MatrixConflictState: Hashable, Sendable {
    var recoveredConcurrentMatrixCount: Int
    var duplicateCategoryIDs: [UUID]
    var overlappingPeriodIDs: [UUID]
    var staleItemIDs: [UUID]

    init(
        recoveredConcurrentMatrixCount: Int = 0,
        duplicateCategoryIDs: [UUID] = [],
        overlappingPeriodIDs: [UUID] = [],
        staleItemIDs: [UUID] = []
    ) {
        self.recoveredConcurrentMatrixCount = recoveredConcurrentMatrixCount
        self.duplicateCategoryIDs = duplicateCategoryIDs
        self.overlappingPeriodIDs = overlappingPeriodIDs
        self.staleItemIDs = staleItemIDs
    }

    var requiresMatrixEdit: Bool {
        !duplicateCategoryIDs.isEmpty || !overlappingPeriodIDs.isEmpty
    }

    var isEmpty: Bool {
        recoveredConcurrentMatrixCount == 0
            && duplicateCategoryIDs.isEmpty
            && overlappingPeriodIDs.isEmpty
            && staleItemIDs.isEmpty
    }

    var summary: String {
        var parts: [String] = []
        if recoveredConcurrentMatrixCount > 0 {
            parts.append("Recovered \(recoveredConcurrentMatrixCount) concurrently created Matrix")
        }
        if !duplicateCategoryIDs.isEmpty {
            parts.append("\(duplicateCategoryIDs.count) duplicate category binding")
        }
        if !overlappingPeriodIDs.isEmpty {
            parts.append("overlapping Periods")
        }
        if !staleItemIDs.isEmpty {
            parts.append("\(staleItemIDs.count) item placement repaired")
        }
        return parts.joined(separator: "; ")
    }
}

enum MatrixConfigurationError: Error, Equatable, Sendable {
    case invalidDateRange
    case invalidPeriodLength
    case overlappingPeriods
    case duplicateCategoryBinding
}
