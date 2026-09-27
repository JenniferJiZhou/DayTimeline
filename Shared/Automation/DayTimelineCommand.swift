import Foundation

enum DayTimelineItemKind: String, Codable, CaseIterable {
    case plan, actual, ddl, personalTask, tinyTask, focus
}

enum DayTimelineCommandName: String, Codable {
    case list, create, update, prepareDelete, confirmDelete
    case listCategories, createCategory, updateCategory
    case prepareDeleteCategory, confirmDeleteCategory
    case listPlanOccurrences
    case prepareDeletePlanOccurrence, confirmDeletePlanOccurrence
    case endPlanSeriesFrom
    case getFocus, startFocus, pauseFocus, resumeFocus, finishFocus
}

struct DayTimelineCommandRequest: Codable {
    var id: UUID
    var command: DayTimelineCommandName
    var kind: DayTimelineItemKind?
    var itemID: String?
    var title: String?
    var start: String?
    var end: String?
    var due: String?
    var categoryName: String?
    var note: String?
    var taskKind: String?
    var countdownSeconds: Double?
    var confirmationToken: String?
    var isAllDay: Bool? = nil
    var targetDate: String? = nil
    var targetTime: String? = nil
    var rangeStartDate: String? = nil
    var rangeStartTime: String? = nil
    var remindAt: String? = nil
    var isHighImportance: Bool? = nil
    var isCompleted: Bool? = nil
    var categoryDomain: DayTimelineCategoryDomain? = nil
    var name: String? = nil
    var symbolName: String? = nil
    var colorName: String? = nil
    var parentCategoryID: String? = nil
    var clearParent: Bool? = nil
    var sortOrder: Int? = nil
    var isGroup: Bool? = nil
    var isTaskCategory: Bool? = nil
    var includeArchived: Bool? = nil
    var rangeStart: String? = nil
    var rangeEnd: String? = nil
    var seriesID: String? = nil
    var occurrenceStart: String? = nil
    var cutoffDate: String? = nil
}

struct DayTimelineCommandItem: Codable {
    var id: String
    var kind: DayTimelineItemKind
    var title: String
    var start: String?
    var end: String?
    var due: String?
    var state: String?
    var isAllDay: Bool? = nil
    var targetDate: String? = nil
    var targetTime: String? = nil
    var rangeStartDate: String? = nil
    var rangeStartTime: String? = nil
    var remindAt: String? = nil
    var isHighImportance: Bool? = nil
    var isCompleted: Bool? = nil
    var categoryID: String? = nil
    var categoryName: String? = nil
    var seriesID: String? = nil
    var occurrenceStart: String? = nil
    var occurrenceEnd: String? = nil
    var repeatEndDate: String? = nil
}

struct DayTimelineCommandCategory: Codable, Equatable {
    var id: String
    var domain: DayTimelineCategoryDomain
    var name: String
    var displayName: String
    var symbolName: String
    var colorName: String
    var parentCategoryID: String?
    var sortOrder: Int
    var isGroup: Bool
    var isTaskCategory: Bool
    var isArchived: Bool
}

struct DayTimelineCommandResponse: Codable {
    var id: UUID
    var success: Bool
    var message: String
    var items: [DayTimelineCommandItem] = []
    var categories: [DayTimelineCommandCategory] = []
    var confirmationToken: String?
}

enum DayTimelineCommandError: Error, Equatable {
    case missingKind, missingID, missingTitle, invalidDate, invalidTimeRange
    case missingCategory, missingCategoryDomain, missingName, invalidCategoryParent
    case duplicateCategory, ambiguousCategory, categoryHasChildren
    case missingRange, missingOccurrence, occurrenceNotFound, nonRepeatingOccurrence
    case notFound, confirmationRequired, unsupported
}

enum DayTimelineCategoryDomain: String, Codable, Equatable, CaseIterable {
    case life
    case deadline
}

enum DayTimelineCategoryUpdatePolicy {
    static func domain(for kind: DayTimelineItemKind) -> DayTimelineCategoryDomain? {
        switch kind {
        case .plan, .actual:
            return .life
        case .ddl:
            return .deadline
        case .personalTask, .tinyTask, .focus:
            return nil
        }
    }
}

enum DayTimelineAllDayPolicy {
    static func normalizedRange(
        start: Date,
        end: Date,
        calendar: Calendar = .current
    ) -> (start: Date, end: Date) {
        let normalizedStart = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        let minimumEnd = calendar.date(byAdding: .day, value: 1, to: normalizedStart)!
        return (normalizedStart, endDay > normalizedStart ? endDay : minimumEnd)
    }
}

enum DayTimelineMemoCommandPolicy {
    static func reminderIdentifier(id: UUID, remindAt: Date?, now: Date = .now) -> String? {
        guard let remindAt, remindAt > now else { return nil }
        return "memo-\(id.uuidString)-reminder"
    }
}

enum DayTimelineCommandValidator {
    static let formatter: ISO8601DateFormatter = {
        let value = ISO8601DateFormatter()
        value.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return value
    }()

    static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    static func validate(_ request: DayTimelineCommandRequest) throws {
        let additionalDates = [
            request.targetDate,
            request.targetTime,
            request.rangeStartDate,
            request.rangeStartTime,
            request.remindAt,
            request.rangeStart,
            request.rangeEnd,
            request.occurrenceStart,
            request.cutoffDate
        ]
        if additionalDates.contains(where: { $0 != nil && date($0) == nil }) {
            throw DayTimelineCommandError.invalidDate
        }

        switch request.command {
        case .create:
            guard request.kind != nil else { throw DayTimelineCommandError.missingKind }
            guard !(request.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) else {
                throw DayTimelineCommandError.missingTitle
            }
            if request.kind == .plan || request.kind == .actual {
                guard let start = date(request.start), let end = date(request.end) else {
                    throw DayTimelineCommandError.invalidDate
                }
                guard end > start else { throw DayTimelineCommandError.invalidTimeRange }
            } else if request.kind == .ddl {
                guard date(request.due) != nil else { throw DayTimelineCommandError.invalidDate }
            } else if request.due != nil, date(request.due) == nil {
                throw DayTimelineCommandError.invalidDate
            }
        case .update:
            guard request.kind != nil else { throw DayTimelineCommandError.missingKind }
            guard request.itemID != nil else { throw DayTimelineCommandError.missingID }
            if request.start != nil, date(request.start) == nil { throw DayTimelineCommandError.invalidDate }
            if request.end != nil, date(request.end) == nil { throw DayTimelineCommandError.invalidDate }
            if request.due != nil, date(request.due) == nil { throw DayTimelineCommandError.invalidDate }
            if let start = date(request.start), let end = date(request.end), end <= start {
                throw DayTimelineCommandError.invalidTimeRange
            }
        case .prepareDelete, .confirmDelete:
            guard request.kind != nil else { throw DayTimelineCommandError.missingKind }
            guard request.itemID != nil else { throw DayTimelineCommandError.missingID }
        case .createCategory:
            guard request.categoryDomain != nil else {
                throw DayTimelineCommandError.missingCategoryDomain
            }
            guard !(request.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) else {
                throw DayTimelineCommandError.missingName
            }
        case .updateCategory, .prepareDeleteCategory, .confirmDeleteCategory:
            guard request.categoryDomain != nil else {
                throw DayTimelineCommandError.missingCategoryDomain
            }
            guard request.itemID != nil else { throw DayTimelineCommandError.missingID }
        case .listPlanOccurrences:
            guard let start = date(request.rangeStart), let end = date(request.rangeEnd) else {
                throw DayTimelineCommandError.missingRange
            }
            guard end > start else { throw DayTimelineCommandError.invalidTimeRange }
        case .prepareDeletePlanOccurrence, .confirmDeletePlanOccurrence:
            guard request.seriesID != nil else { throw DayTimelineCommandError.missingID }
            guard date(request.occurrenceStart) != nil else {
                throw DayTimelineCommandError.missingOccurrence
            }
        case .endPlanSeriesFrom:
            guard request.seriesID != nil else { throw DayTimelineCommandError.missingID }
            guard date(request.cutoffDate) != nil else {
                throw DayTimelineCommandError.invalidDate
            }
        case .startFocus:
            if let seconds = request.countdownSeconds, seconds <= 0 {
                throw DayTimelineCommandError.invalidTimeRange
            }
        default: break
        }
    }
}

final class DayTimelineDeletionApprovals: @unchecked Sendable {
    static let shared = DayTimelineDeletionApprovals()
    private struct Approval { let kind: DayTimelineItemKind; let itemID: String; let expires: Date }
    private var values: [String: Approval] = [:]
    private let lock = NSLock()

    func prepare(kind: DayTimelineItemKind, itemID: String, now: Date = .now) -> String {
        lock.lock()
        defer { lock.unlock() }
        let token = UUID().uuidString
        values = values.filter { $0.value.expires > now }
        values[token] = Approval(kind: kind, itemID: itemID, expires: now.addingTimeInterval(300))
        return token
    }

    func consume(token: String, kind: DayTimelineItemKind, itemID: String, now: Date = .now) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let approval = values.removeValue(forKey: token) else { return false }
        return approval.kind == kind && approval.itemID == itemID && now < approval.expires
    }
}

final class DayTimelineScopedDeletionApprovals: @unchecked Sendable {
    static let shared = DayTimelineScopedDeletionApprovals()
    private struct Approval { let scope: String; let identity: String; let expires: Date }
    private var values: [String: Approval] = [:]
    private let lock = NSLock()

    func prepare(scope: String, identity: String, now: Date = .now) -> String {
        lock.lock()
        defer { lock.unlock() }
        let token = UUID().uuidString
        values = values.filter { $0.value.expires > now }
        values[token] = Approval(scope: scope, identity: identity, expires: now.addingTimeInterval(300))
        return token
    }

    func consume(token: String, scope: String, identity: String, now: Date = .now) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let approval = values.removeValue(forKey: token) else { return false }
        return approval.scope == scope && approval.identity == identity && now < approval.expires
    }
}
