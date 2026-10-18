import Foundation
import SwiftData

@Model
final class PersistedMatrix {
    var id: UUID = UUID()
    var name: String = ""
    var startDate: Date = Date.now
    var endDateExclusive: Date = Date.now
    var periodGenerationModeRawValue: String = "weekly"
    var periodFixedDayCount: Int = 7
    var showPeriodDateRanges: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    var periodGenerationMode: MatrixPeriodGenerationMode {
        get {
            switch periodGenerationModeRawValue {
            case "fixedDays":
                .fixedDays(max(periodFixedDayCount, 1))
            case "custom":
                .custom
            default:
                .weekly
            }
        }
        set {
            switch newValue {
            case .weekly:
                periodGenerationModeRawValue = "weekly"
                periodFixedDayCount = 7
            case let .fixedDays(days):
                periodGenerationModeRawValue = "fixedDays"
                periodFixedDayCount = max(days, 1)
            case .custom:
                periodGenerationModeRawValue = "custom"
                periodFixedDayCount = 7
            }
        }
    }

    init(
        id: UUID = UUID(),
        name: String = "",
        startDate: Date = .now,
        endDateExclusive: Date = .now,
        periodGenerationMode: MatrixPeriodGenerationMode = .weekly,
        showPeriodDateRanges: Bool = false,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.startDate = startDate
        self.endDateExclusive = endDateExclusive
        self.periodGenerationMode = periodGenerationMode
        self.showPeriodDateRanges = showPeriodDateRanges
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class PersistedMatrixPeriod {
    var id: UUID = UUID()
    var matrixId: UUID = UUID()
    var title: String = ""
    var startDate: Date = Date.now
    var endDateExclusive: Date = Date.now
    var sortOrder: Int = 0
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        matrixId: UUID = UUID(),
        title: String = "",
        startDate: Date = .now,
        endDateExclusive: Date = .now,
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.matrixId = matrixId
        self.title = title
        self.startDate = startDate
        self.endDateExclusive = endDateExclusive
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class PersistedMatrixRow {
    var id: UUID = UUID()
    var matrixId: UUID = UUID()
    var name: String = ""
    var lifeCategoryId: UUID = UUID()
    var sortOrder: Int = 0
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        matrixId: UUID = UUID(),
        name: String = "",
        lifeCategoryId: UUID = UUID(),
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.matrixId = matrixId
        self.name = name
        self.lifeCategoryId = lifeCategoryId
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class PersistedMatrixItem {
    var id: UUID = UUID()
    var matrixId: UUID = UUID()
    var rowId: UUID?
    var lifeCategoryId: UUID = UUID()
    var currentPeriodId: UUID?
    var originalPeriodId: UUID?
    var placementStartDate: Date?
    var placementEndDateExclusive: Date?
    var title: String = ""
    var note: String = ""
    var statusRawValue: String = MatrixItemStatus.planned.rawValue
    var sourceRawValue: String = MatrixItemSource.manual.rawValue
    var needsPlacementReasonRawValue: String?
    var completedAt: Date?
    var sortOrder: Double = 0
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    var status: MatrixItemStatus {
        get {
            MatrixItemStatus(rawValue: statusRawValue) ?? .planned
        }
        set {
            statusRawValue = newValue.rawValue
        }
    }

    var source: MatrixItemSource {
        get {
            MatrixItemSource(rawValue: sourceRawValue) ?? .manual
        }
        set {
            sourceRawValue = newValue.rawValue
        }
    }

    var needsPlacementReason: MatrixNeedsPlacementReason? {
        get {
            needsPlacementReasonRawValue.flatMap(MatrixNeedsPlacementReason.init(rawValue:))
        }
        set {
            needsPlacementReasonRawValue = newValue?.rawValue
        }
    }

    init(
        id: UUID = UUID(),
        matrixId: UUID = UUID(),
        rowId: UUID? = nil,
        lifeCategoryId: UUID = UUID(),
        currentPeriodId: UUID? = nil,
        originalPeriodId: UUID? = nil,
        placementStartDate: Date? = nil,
        placementEndDateExclusive: Date? = nil,
        title: String = "",
        note: String = "",
        status: MatrixItemStatus = .planned,
        source: MatrixItemSource = .manual,
        needsPlacementReason: MatrixNeedsPlacementReason? = nil,
        completedAt: Date? = nil,
        sortOrder: Double = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.matrixId = matrixId
        self.rowId = rowId
        self.lifeCategoryId = lifeCategoryId
        self.currentPeriodId = currentPeriodId
        self.originalPeriodId = originalPeriodId
        self.placementStartDate = placementStartDate
        self.placementEndDateExclusive = placementEndDateExclusive
        self.title = title
        self.note = note
        self.statusRawValue = status.rawValue
        self.sourceRawValue = source.rawValue
        self.needsPlacementReasonRawValue = needsPlacementReason?.rawValue
        self.completedAt = completedAt
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class PersistedMatrixTransition {
    var id: UUID = UUID()
    var matrixId: UUID = UUID()
    var itemId: UUID = UUID()
    var fromPeriodId: UUID?
    var toPeriodId: UUID?
    var reasonRawValue: String = MatrixTransitionReason.created.rawValue
    var resultingStatusRawValue: String = MatrixItemStatus.planned.rawValue
    var idempotencyKey: String = ""
    var occurredAt: Date = Date.now

    var reason: MatrixTransitionReason {
        get {
            MatrixTransitionReason(rawValue: reasonRawValue) ?? .created
        }
        set {
            reasonRawValue = newValue.rawValue
        }
    }

    var resultingStatus: MatrixItemStatus {
        get {
            MatrixItemStatus(rawValue: resultingStatusRawValue) ?? .planned
        }
        set {
            resultingStatusRawValue = newValue.rawValue
        }
    }

    init(
        id: UUID = UUID(),
        matrixId: UUID = UUID(),
        itemId: UUID = UUID(),
        fromPeriodId: UUID? = nil,
        toPeriodId: UUID? = nil,
        reason: MatrixTransitionReason = .created,
        resultingStatus: MatrixItemStatus = .planned,
        idempotencyKey: String = "",
        occurredAt: Date = .now
    ) {
        self.id = id
        self.matrixId = matrixId
        self.itemId = itemId
        self.fromPeriodId = fromPeriodId
        self.toPeriodId = toPeriodId
        self.reasonRawValue = reason.rawValue
        self.resultingStatusRawValue = resultingStatus.rawValue
        self.idempotencyKey = idempotencyKey
        self.occurredAt = occurredAt
    }
}
