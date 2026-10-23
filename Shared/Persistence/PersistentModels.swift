import Foundation
import SwiftData

@Model
final class PersistedLifeCategory {
    var id: UUID = UUID()
    var name: String = ""
    var symbolName: String = "circle"
    var colorName: String = "blue"
    var parentIdValue: String? = nil
    var sortOrder: Int = 0
    var isGroup: Bool = false
    var isTaskCategory: Bool = false
    var isArchived: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    var parentId: UUID? {
        get {
            guard let parentIdValue else {
                return nil
            }

            return UUID(uuidString: parentIdValue)
        }
        set {
            parentIdValue = newValue?.uuidString
        }
    }

    init(
        id: UUID = UUID(),
        name: String,
        symbolName: String,
        colorName: String,
        parentId: UUID? = nil,
        sortOrder: Int,
        isGroup: Bool = false,
        isTaskCategory: Bool = false,
        isArchived: Bool = false,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorName = colorName
        self.parentIdValue = parentId?.uuidString
        self.sortOrder = sortOrder
        self.isGroup = isGroup
        self.isTaskCategory = isTaskCategory
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class PersistedScheduledEvent {
    var archivedAt: Date?
    var archivedOccurrenceStartTimeValues: [Double] = []
    var id: UUID = UUID()
    var title: String = ""
    var categoryId: UUID = UUID()
    var startTime: Date = Date.now
    var endTime: Date = Date.now
    var isAllDay: Bool = false
    var note: String?
    var locationName: String?
    var repeatRuleRawValue: String?
    var repeatEndDate: Date?
    var excludedOccurrenceStartTimeValues: [Double] = []
    var customRepeatInterval: Int = 1
    var customRepeatUnitRawValue: String?
    var customRepeatWeekdayValues: [Int] = []
    var customRepeatMonthDayValues: [Int] = []
    var linkedTaskKindRaw: String?
    var linkedTaskId: String?
    var linkedTaskTitleSnapshot: String?
    var linkedTaskCategoryNameSnapshot: String?
    var linkedTaskDateSnapshot: Date?
    var linkedDeadlineOccurrenceDueDate: Date?

    init(
        id: UUID = UUID(),
        title: String,
        categoryId: UUID,
        startTime: Date,
        endTime: Date,
        isAllDay: Bool = false,
        note: String? = nil,
        locationName: String? = nil,
        repeatRuleRawValue: String? = EventRepeatRule.none.rawValue,
        repeatEndDate: Date? = nil,
        excludedOccurrenceStartTimeValues: [Double] = [],
        customRepeatInterval: Int = 1,
        customRepeatUnitRawValue: String? = CustomRepeatUnit.week.rawValue,
        customRepeatWeekdayValues: [Int] = [],
        customRepeatMonthDayValues: [Int] = [],
        linkedTaskKindRaw: String? = nil,
        linkedTaskId: String? = nil,
        linkedTaskTitleSnapshot: String? = nil,
        linkedTaskCategoryNameSnapshot: String? = nil,
        linkedTaskDateSnapshot: Date? = nil,
        linkedDeadlineOccurrenceDueDate: Date? = nil,
        archivedAt: Date? = nil,
        archivedOccurrenceStartTimeValues: [Double] = []
    ) {
        self.id = id
        self.archivedAt = archivedAt
        self.archivedOccurrenceStartTimeValues = archivedOccurrenceStartTimeValues
        self.title = title
        self.categoryId = categoryId
        self.startTime = startTime
        self.endTime = endTime
        self.isAllDay = isAllDay
        self.note = note
        self.locationName = locationName
        self.repeatRuleRawValue = repeatRuleRawValue
        self.repeatEndDate = repeatEndDate
        self.excludedOccurrenceStartTimeValues = excludedOccurrenceStartTimeValues
        self.customRepeatInterval = customRepeatInterval
        self.customRepeatUnitRawValue = customRepeatUnitRawValue
        self.customRepeatWeekdayValues = customRepeatWeekdayValues
        self.customRepeatMonthDayValues = customRepeatMonthDayValues
        self.linkedTaskKindRaw = linkedTaskKindRaw
        self.linkedTaskId = linkedTaskId
        self.linkedTaskTitleSnapshot = linkedTaskTitleSnapshot
        self.linkedTaskCategoryNameSnapshot = linkedTaskCategoryNameSnapshot
        self.linkedTaskDateSnapshot = linkedTaskDateSnapshot
        self.linkedDeadlineOccurrenceDueDate = linkedDeadlineOccurrenceDueDate
    }
}

@Model
final class PersistedActualSession {
    var offTaskJSON: String? = nil
    var id: UUID = UUID()
    var title: String = ""
    var categoryId: UUID = UUID()
    var startTime: Date = Date.now
    var endTime: Date = Date.now
    var note: String?
    var locationName: String?
    var linkedScheduledEventId: UUID?
    var plannedOccurrenceStartTime: Date?
    var plannedOccurrenceEndTime: Date?
    var plannedTitleSnapshot: String?
    var plannedCategoryNameSnapshot: String?
    var plannedLocationSnapshot: String?
    var plannedNoteSnapshot: String?
    var linkedTaskKindRaw: String?
    var linkedTaskId: String?
    var linkedTaskTitleSnapshot: String?
    var linkedTaskCategoryNameSnapshot: String?
    var linkedTaskDateSnapshot: Date?
    var linkedDeadlineOccurrenceDueDate: Date?
    var originRawValue: String?

    init(
        id: UUID = UUID(),
        title: String,
        categoryId: UUID,
        startTime: Date,
        endTime: Date,
        note: String? = nil,
        locationName: String? = nil,
        linkedScheduledEventId: UUID? = nil,
        plannedOccurrenceStartTime: Date? = nil,
        plannedOccurrenceEndTime: Date? = nil,
        plannedTitleSnapshot: String? = nil,
        plannedCategoryNameSnapshot: String? = nil,
        plannedLocationSnapshot: String? = nil,
        plannedNoteSnapshot: String? = nil,
        linkedTaskKindRaw: String? = nil,
        linkedTaskId: String? = nil,
        linkedTaskTitleSnapshot: String? = nil,
        linkedTaskCategoryNameSnapshot: String? = nil,
        linkedTaskDateSnapshot: Date? = nil,
        linkedDeadlineOccurrenceDueDate: Date? = nil,
        originRawValue: String? = nil,
        offTaskJSON: String? = nil
    ) {
        self.id = id
        self.title = title
        self.categoryId = categoryId
        self.startTime = startTime
        self.endTime = endTime
        self.note = note
        self.locationName = locationName
        self.linkedScheduledEventId = linkedScheduledEventId
        self.plannedOccurrenceStartTime = plannedOccurrenceStartTime
        self.plannedOccurrenceEndTime = plannedOccurrenceEndTime
        self.plannedTitleSnapshot = plannedTitleSnapshot
        self.plannedCategoryNameSnapshot = plannedCategoryNameSnapshot
        self.plannedLocationSnapshot = plannedLocationSnapshot
        self.plannedNoteSnapshot = plannedNoteSnapshot
        self.linkedTaskKindRaw = linkedTaskKindRaw
        self.linkedTaskId = linkedTaskId
        self.linkedTaskTitleSnapshot = linkedTaskTitleSnapshot
        self.linkedTaskCategoryNameSnapshot = linkedTaskCategoryNameSnapshot
        self.linkedTaskDateSnapshot = linkedTaskDateSnapshot
        self.linkedDeadlineOccurrenceDueDate = linkedDeadlineOccurrenceDueDate
        self.originRawValue = originRawValue
        self.offTaskJSON = offTaskJSON
    }
}

@Model
final class PersistedDeadlineCategory {
    var id: UUID = UUID()
    var name: String = ""
    var symbolName: String = "circle"
    var colorName: String = "blue"
    var parentIdValue: String? = nil
    var sortOrder: Int = 0
    var parentCategoryId: UUID?
    var isGroup: Bool = false
    var isArchived: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    var parentId: UUID? {
        get {
            if let parentIdValue = parentIdValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !parentIdValue.isEmpty,
               let parentId = UUID(uuidString: parentIdValue) {
                return parentId
            }

            return parentCategoryId
        }
        set {
            parentIdValue = newValue?.uuidString
            parentCategoryId = newValue
        }
    }

    init(
        id: UUID = UUID(),
        name: String,
        symbolName: String,
        colorName: String,
        sortOrder: Int,
        parentCategoryId: UUID? = nil,
        parentId: UUID? = nil,
        isGroup: Bool = false,
        isArchived: Bool = false,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        let resolvedParentId = parentId ?? parentCategoryId

        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorName = colorName
        self.sortOrder = sortOrder
        self.parentIdValue = resolvedParentId?.uuidString
        self.parentCategoryId = resolvedParentId
        self.isGroup = isGroup
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class PersistedDeadlineItem {
    var id: UUID = UUID()
    var title: String = ""
    var dueDate: Date = Date.now
    var categoryId: UUID = UUID()
    var note: String = ""
    var isCompleted: Bool = false
    var createdAt: Date = Date.now
    var repeatRuleRawValue: String?
    var completedOccurrenceDueDateValues: [Double] = []
    var excludedOccurrenceDueDateValues: [Double] = []
    var repeatEndDate: Date?
    var customRepeatInterval: Int = 1
    var customRepeatUnitRawValue: String?
    var customRepeatWeekdayValues: [Int] = []
    var customRepeatMonthDayValues: [Int] = []
    var remindAt: Date?
    var reminderNotificationIdentifier: String?
    var reminderScopeRaw: String?
    var reminderOccurrenceDate: Date?

    init(
        id: UUID = UUID(),
        title: String,
        dueDate: Date,
        categoryId: UUID,
        note: String,
        isCompleted: Bool,
        createdAt: Date,
        repeatRuleRawValue: String? = DeadlineRepeatRule.none.rawValue,
        completedOccurrenceDueDateValues: [Double] = [],
        excludedOccurrenceDueDateValues: [Double] = [],
        repeatEndDate: Date? = nil,
        customRepeatInterval: Int = 1,
        customRepeatUnitRawValue: String? = CustomRepeatUnit.week.rawValue,
        customRepeatWeekdayValues: [Int] = [],
        customRepeatMonthDayValues: [Int] = [],
        remindAt: Date? = nil,
        reminderNotificationIdentifier: String? = nil,
        reminderScopeRaw: String? = nil,
        reminderOccurrenceDate: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.dueDate = dueDate
        self.categoryId = categoryId
        self.note = note
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.repeatRuleRawValue = repeatRuleRawValue
        self.completedOccurrenceDueDateValues = completedOccurrenceDueDateValues
        self.excludedOccurrenceDueDateValues = excludedOccurrenceDueDateValues
        self.repeatEndDate = repeatEndDate
        self.customRepeatInterval = customRepeatInterval
        self.customRepeatUnitRawValue = customRepeatUnitRawValue
        self.customRepeatWeekdayValues = customRepeatWeekdayValues
        self.customRepeatMonthDayValues = customRepeatMonthDayValues
        self.remindAt = remindAt
        self.reminderNotificationIdentifier = reminderNotificationIdentifier
        self.reminderScopeRaw = reminderScopeRaw
        self.reminderOccurrenceDate = reminderOccurrenceDate
    }
}

@Model
final class PersistedActiveTimer {
    var idValue: String
    var modeRawValue: String
    var activeTimerModeRawValue: String = ActiveTimerMode.regular.rawValue
    var title: String
    var categoryName: String?
    var categorySymbolName: String?
    var categoryColorName: String?
    var countdownDurationSeconds: Double?
    var startedAt: Date?
    var pausedAt: Date?
    var completedAt: Date?
    var accumulatedPausedSeconds: Double
    var activeSegmentBoundaryValues: [Double] = []
    var currentActiveSegmentStartedAt: Date?
    var stateRawValue: String
    var createdAt: Date
    var updatedAt: Date
    var linkedTaskKindRaw: String?
    var linkedTaskId: String?
    var linkedTaskTitleSnapshot: String?
    var linkedTaskCategoryNameSnapshot: String?
    var linkedTaskDateSnapshot: Date?
    var linkedDeadlineOccurrenceDueDate: Date?
    var sharedSessionID: String?
    var sharedRevision: Int = 0
    var sharedOriginDeviceID: String?

    var mode: ActiveTimerMode {
        get {
            let rawValue = activeTimerModeRawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawValue.isEmpty else {
                return .regular
            }

            return ActiveTimerMode(rawValue: rawValue) ?? .regular
        }
        set {
            activeTimerModeRawValue = newValue.rawValue
        }
    }

    init(
        idValue: String = UUID().uuidString,
        modeRawValue: String,
        activeTimerMode: ActiveTimerMode = .regular,
        title: String = "",
        categoryName: String? = nil,
        categorySymbolName: String? = nil,
        categoryColorName: String? = nil,
        countdownDurationSeconds: Double? = nil,
        startedAt: Date? = nil,
        pausedAt: Date? = nil,
        completedAt: Date? = nil,
        accumulatedPausedSeconds: Double = 0,
        activeSegmentBoundaryValues: [Double] = [],
        currentActiveSegmentStartedAt: Date? = nil,
        stateRawValue: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        linkedTaskKindRaw: String? = nil,
        linkedTaskId: String? = nil,
        linkedTaskTitleSnapshot: String? = nil,
        linkedTaskCategoryNameSnapshot: String? = nil,
        linkedTaskDateSnapshot: Date? = nil,
        linkedDeadlineOccurrenceDueDate: Date? = nil,
        sharedSessionID: String? = nil,
        sharedRevision: Int = 0,
        sharedOriginDeviceID: String? = nil
    ) {
        self.idValue = idValue
        self.modeRawValue = modeRawValue
        self.activeTimerModeRawValue = activeTimerMode.rawValue
        self.title = title
        self.categoryName = categoryName
        self.categorySymbolName = categorySymbolName
        self.categoryColorName = categoryColorName
        self.countdownDurationSeconds = countdownDurationSeconds
        self.startedAt = startedAt
        self.pausedAt = pausedAt
        self.completedAt = completedAt
        self.accumulatedPausedSeconds = accumulatedPausedSeconds
        self.activeSegmentBoundaryValues = activeSegmentBoundaryValues
        self.currentActiveSegmentStartedAt = currentActiveSegmentStartedAt
        self.stateRawValue = stateRawValue
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.linkedTaskKindRaw = linkedTaskKindRaw
        self.linkedTaskId = linkedTaskId
        self.linkedTaskTitleSnapshot = linkedTaskTitleSnapshot
        self.linkedTaskCategoryNameSnapshot = linkedTaskCategoryNameSnapshot
        self.linkedTaskDateSnapshot = linkedTaskDateSnapshot
        self.linkedDeadlineOccurrenceDueDate = linkedDeadlineOccurrenceDueDate
        self.sharedSessionID = sharedSessionID
        self.sharedRevision = sharedRevision
        self.sharedOriginDeviceID = sharedOriginDeviceID
    }
}

@Model
final class PersistedSharedFocusSession {
    var idValue: String = UUID().uuidString
    var title: String = ""
    var modeRawValue: String = SharedFocusSessionMode.openEnded.rawValue
    var countdownDurationSeconds: Double?
    var startedAt: Date = Date.now
    var pausedAt: Date?
    var completedAt: Date?
    var accumulatedPausedSeconds: Double = 0
    var stateRawValue: String = SharedFocusSessionState.running.rawValue
    var originDeviceID: String = ""
    var revision: Int = 1
    var updatedAt: Date = Date.now

    init(snapshot: SharedFocusSessionSnapshot) {
        apply(snapshot)
    }

    var snapshot: SharedFocusSessionSnapshot {
        SharedFocusSessionSnapshot(
            id: UUID(uuidString: idValue) ?? UUID(), title: title,
            mode: SharedFocusSessionMode(rawValue: modeRawValue) ?? .openEnded,
            countdownDurationSeconds: countdownDurationSeconds,
            startedAt: startedAt, pausedAt: pausedAt, completedAt: completedAt,
            accumulatedPausedSeconds: accumulatedPausedSeconds,
            state: SharedFocusSessionState(rawValue: stateRawValue) ?? .completed,
            originDeviceID: originDeviceID, revision: revision, updatedAt: updatedAt
        )
    }

    func apply(_ value: SharedFocusSessionSnapshot) {
        idValue = value.id.uuidString
        title = value.title
        modeRawValue = value.mode.rawValue
        countdownDurationSeconds = value.countdownDurationSeconds
        startedAt = value.startedAt
        pausedAt = value.pausedAt
        completedAt = value.completedAt
        accumulatedPausedSeconds = value.accumulatedPausedSeconds
        stateRawValue = value.state.rawValue
        originDeviceID = value.originDeviceID
        revision = value.revision
        updatedAt = value.updatedAt
    }
}

@Model
final class PersistedFocusItem {
    var idValue: String = UUID().uuidString
    var title: String = ""
    var categoryName: String = ""
    var categorySymbolName: String = "circle"
    var categoryColorName: String = "blue"
    var sourceKindRawValue: String = ""
    var timerModeRawValue: String = ""
    var countdownDurationSeconds: Double?
    var isArchived: Bool = false
    var sortOrder: Double = 0
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var linkedTaskKindRaw: String?
    var linkedTaskId: String?
    var linkedTaskTitleSnapshot: String?
    var linkedTaskCategoryNameSnapshot: String?
    var linkedTaskDateSnapshot: Date?
    var linkedDeadlineOccurrenceDueDate: Date?

    init(
        idValue: String = UUID().uuidString,
        title: String,
        categoryName: String,
        categorySymbolName: String,
        categoryColorName: String,
        sourceKindRawValue: String,
        timerModeRawValue: String,
        countdownDurationSeconds: Double? = nil,
        isArchived: Bool = false,
        sortOrder: Double,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        linkedTaskKindRaw: String? = nil,
        linkedTaskId: String? = nil,
        linkedTaskTitleSnapshot: String? = nil,
        linkedTaskCategoryNameSnapshot: String? = nil,
        linkedTaskDateSnapshot: Date? = nil,
        linkedDeadlineOccurrenceDueDate: Date? = nil
    ) {
        self.idValue = idValue
        self.title = title
        self.categoryName = categoryName
        self.categorySymbolName = categorySymbolName
        self.categoryColorName = categoryColorName
        self.sourceKindRawValue = sourceKindRawValue
        self.timerModeRawValue = timerModeRawValue
        self.countdownDurationSeconds = countdownDurationSeconds
        self.isArchived = isArchived
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.linkedTaskKindRaw = linkedTaskKindRaw
        self.linkedTaskId = linkedTaskId
        self.linkedTaskTitleSnapshot = linkedTaskTitleSnapshot
        self.linkedTaskCategoryNameSnapshot = linkedTaskCategoryNameSnapshot
        self.linkedTaskDateSnapshot = linkedTaskDateSnapshot
        self.linkedDeadlineOccurrenceDueDate = linkedDeadlineOccurrenceDueDate
    }
}

@Model
final class PersistedPersonalTaskItem {
    var idValue: String = UUID().uuidString
    var kindRawValue: String = ""
    var title: String = ""
    var note: String = ""
    var isCompleted: Bool = false
    var isArchived: Bool = false
    var targetDate: Date?
    var categoryName: String? = nil
    var colorHex: String? = nil
    var symbolName: String? = nil
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var sortOrder: Double = 0

    init(
        idValue: String = UUID().uuidString,
        kindRawValue: String,
        title: String,
        note: String = "",
        isCompleted: Bool = false,
        isArchived: Bool = false,
        targetDate: Date? = nil,
        categoryName: String? = nil,
        colorHex: String? = nil,
        symbolName: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        sortOrder: Double
    ) {
        self.idValue = idValue
        self.kindRawValue = kindRawValue
        self.title = title
        self.note = note
        self.isCompleted = isCompleted
        self.isArchived = isArchived
        self.targetDate = targetDate
        self.categoryName = categoryName
        self.colorHex = colorHex
        self.symbolName = symbolName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sortOrder = sortOrder
    }
}

@Model
final class PersistedPersonalTaskProgressEntry {
    var idValue: String = UUID().uuidString
    var parentTaskIdValue: String = ""
    var text: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        idValue: String = UUID().uuidString,
        parentTaskIdValue: String,
        text: String,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.idValue = idValue
        self.parentTaskIdValue = parentTaskIdValue
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class PersistedTinyTaskItem {
    var id: UUID = UUID()
    var title: String = ""
    var targetDate: Date?
    var rangeStartDate: Date?
    var targetTime: Date?
    var rangeStartTime: Date?
    var remindAt: Date?
    var reminderNotificationIdentifier: String?
    var isHighImportance: Bool = false
    var createdAt: Date = Date.now
    var completedAt: Date?
    var sortOrder: Int = 0
    var isArchived: Bool = false

    init(
        id: UUID = UUID(),
        title: String,
        targetDate: Date? = nil,
        rangeStartDate: Date? = nil,
        targetTime: Date? = nil,
        rangeStartTime: Date? = nil,
        remindAt: Date? = nil,
        reminderNotificationIdentifier: String? = nil,
        isHighImportance: Bool = false,
        createdAt: Date = .now,
        completedAt: Date? = nil,
        sortOrder: Int,
        isArchived: Bool = false
    ) {
        self.id = id
        self.title = title
        self.targetDate = targetDate
        self.rangeStartDate = rangeStartDate
        self.targetTime = targetTime
        self.rangeStartTime = rangeStartTime
        self.remindAt = remindAt
        self.reminderNotificationIdentifier = reminderNotificationIdentifier
        self.isHighImportance = isHighImportance
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.sortOrder = sortOrder
        self.isArchived = isArchived
    }
}
