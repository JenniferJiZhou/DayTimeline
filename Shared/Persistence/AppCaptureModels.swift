import Foundation
import SwiftData

enum AppCaptureDefaults {
    static let categoryName = "iPhone"
    static let categorySymbolName = "iphone"
    static let categoryColorName = "blue"
}

enum AppCaptureEventKind: String, Codable {
    case opened
    case closed
}

enum AppCaptureEventSource: String, Codable {
    case shortcutsAutomation
    case deviceLock
    case manualTest
}

enum PendingAppCaptureState: String, Codable {
    case open
    case ready
    case needsReview
    case discarded
    case confirmed
}

enum AppCaptureCloseReason: String, Codable {
    case automation
    case deviceLocked
    case switchedToAnotherTrackedApp
    case reopenedWithoutClose
}

enum AppCaptureWarning: String, Codable {
    case missingStart
    case missingStop
    case nonPositiveDuration
    case belowMinimumDuration
    case excessiveDuration
}

@Model
final class PersistedAppCaptureTemplate {
    var id: UUID
    var name: String
    var symbolName: String
    var colorName: String
    var categoryId: UUID?
    var minimumDurationSeconds: Double
    var isEnabled: Bool
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        symbolName: String = "app.fill",
        colorName: String = "blue",
        categoryId: UUID? = nil,
        minimumDurationSeconds: Double = 60,
        isEnabled: Bool = true,
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorName = colorName
        self.categoryId = categoryId
        self.minimumDurationSeconds = minimumDurationSeconds
        self.isEnabled = isEnabled
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class PersistedAppCaptureEvent {
    var id: UUID
    var templateId: UUID
    var kindRawValue: String
    var sourceRawValue: String
    var occurredAt: Date
    var titleSnapshot: String
    var symbolNameSnapshot: String
    var colorNameSnapshot: String
    var categoryIdSnapshot: UUID?
    var minimumDurationSecondsSnapshot: Double
    var processedAt: Date?
    var createdAt: Date

    var kind: AppCaptureEventKind? {
        AppCaptureEventKind(rawValue: kindRawValue)
    }

    init(
        id: UUID = UUID(),
        templateId: UUID,
        kind: AppCaptureEventKind,
        source: AppCaptureEventSource = .shortcutsAutomation,
        occurredAt: Date = .now,
        titleSnapshot: String,
        symbolNameSnapshot: String,
        colorNameSnapshot: String,
        categoryIdSnapshot: UUID? = nil,
        minimumDurationSecondsSnapshot: Double = 60,
        processedAt: Date? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.templateId = templateId
        self.kindRawValue = kind.rawValue
        self.sourceRawValue = source.rawValue
        self.occurredAt = occurredAt
        self.titleSnapshot = titleSnapshot
        self.symbolNameSnapshot = symbolNameSnapshot
        self.colorNameSnapshot = colorNameSnapshot
        self.categoryIdSnapshot = categoryIdSnapshot
        self.minimumDurationSecondsSnapshot = minimumDurationSecondsSnapshot
        self.processedAt = processedAt
        self.createdAt = createdAt
    }
}

@Model
final class PersistedPendingAppSession {
    var id: UUID
    var templateId: UUID
    var titleSnapshot: String
    var symbolNameSnapshot: String
    var colorNameSnapshot: String
    var categoryIdSnapshot: UUID?
    var minimumDurationSecondsSnapshot: Double
    var startAt: Date
    var endAt: Date?
    var stateRawValue: String
    var closeReasonRawValue: String?
    var warningRawValue: String?
    var startEventId: UUID?
    var endEventId: UUID?
    var confirmedActualSessionId: UUID?
    var confirmedAt: Date?
    var createdAt: Date
    var updatedAt: Date

    var state: PendingAppCaptureState {
        get {
            PendingAppCaptureState(rawValue: stateRawValue) ?? .needsReview
        }
        set {
            stateRawValue = newValue.rawValue
        }
    }

    var warning: AppCaptureWarning? {
        get {
            warningRawValue.flatMap(AppCaptureWarning.init(rawValue:))
        }
        set {
            warningRawValue = newValue?.rawValue
        }
    }

    init(
        id: UUID = UUID(),
        templateId: UUID,
        titleSnapshot: String,
        symbolNameSnapshot: String,
        colorNameSnapshot: String,
        categoryIdSnapshot: UUID? = nil,
        minimumDurationSecondsSnapshot: Double = 60,
        startAt: Date,
        endAt: Date? = nil,
        state: PendingAppCaptureState = .open,
        closeReason: AppCaptureCloseReason? = nil,
        warning: AppCaptureWarning? = nil,
        startEventId: UUID? = nil,
        endEventId: UUID? = nil,
        confirmedActualSessionId: UUID? = nil,
        confirmedAt: Date? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.templateId = templateId
        self.titleSnapshot = titleSnapshot
        self.symbolNameSnapshot = symbolNameSnapshot
        self.colorNameSnapshot = colorNameSnapshot
        self.categoryIdSnapshot = categoryIdSnapshot
        self.minimumDurationSecondsSnapshot = minimumDurationSecondsSnapshot
        self.startAt = startAt
        self.endAt = endAt
        self.stateRawValue = state.rawValue
        self.closeReasonRawValue = closeReason?.rawValue
        self.warningRawValue = warning?.rawValue
        self.startEventId = startEventId
        self.endEventId = endEventId
        self.confirmedActualSessionId = confirmedActualSessionId
        self.confirmedAt = confirmedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
