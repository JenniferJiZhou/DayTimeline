import CoreGraphics
import Foundation

struct ActualSession: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var category: LifeCategory
    var startTime: Date
    var endTime: Date
    var note: String?
    var locationName: String?
    var linkedScheduledEventId: UUID?
    var plannedOccurrenceStartTime: Date? = nil
    var plannedOccurrenceEndTime: Date? = nil
    var plannedTitleSnapshot: String? = nil
    var plannedCategoryNameSnapshot: String? = nil
    var plannedLocationSnapshot: String? = nil
    var plannedNoteSnapshot: String? = nil
    var linkedTaskKindRaw: String? = nil
    var linkedTaskId: String? = nil
    var linkedTaskTitleSnapshot: String? = nil
    var linkedTaskCategoryNameSnapshot: String? = nil
    var linkedTaskDateSnapshot: Date? = nil
    var linkedDeadlineOccurrenceDueDate: Date? = nil
    var originRawValue: String? = nil
    var offTask: ActualOffTask? = nil
}

struct ScheduledPlanLink: Equatable, Hashable {
    var eventID: UUID
    var start: Date
    var end: Date
    var title: String
    var categoryName: String
    var location: String?
    var note: String?

    init(event: ScheduledEvent, start: Date? = nil, end: Date? = nil) {
        eventID = event.id
        self.start = start ?? event.startTime
        self.end = end ?? event.endTime
        title = event.title
        categoryName = event.category.name
        location = event.locationName
        note = event.note
    }

    var occurrenceKey: String {
        "\(eventID.uuidString)-\(Int64(start.timeIntervalSinceReferenceDate.rounded()))"
    }
}

/// Preserves even older links whose planned snapshot is incomplete.
struct ActualPlanLinkState: Equatable {
    var eventID: UUID?
    var start: Date?
    var end: Date?
    var title: String?
    var categoryName: String?
    var location: String?
    var note: String?

    init(session: ActualSession) {
        eventID = session.linkedScheduledEventId
        start = session.plannedOccurrenceStartTime
        end = session.plannedOccurrenceEndTime
        title = session.plannedTitleSnapshot
        categoryName = session.plannedCategoryNameSnapshot
        location = session.plannedLocationSnapshot
        note = session.plannedNoteSnapshot
    }

    init(link: ScheduledPlanLink?) {
        eventID = link?.eventID
        start = link?.start
        end = link?.end
        title = link?.title
        categoryName = link?.categoryName
        location = link?.location
        note = link?.note
    }

    func matches(_ link: ScheduledPlanLink) -> Bool {
        eventID == link.eventID && start.map { abs($0.timeIntervalSince(link.start)) < 1 } == true
    }
}

struct TimelineAssociationReceipt {
    struct Change {
        var actualID: UUID
        var before: ActualPlanLinkState
        var after: ActualPlanLinkState
    }
    var changes: [Change]
}

struct TimelineSessionReference: Equatable, Hashable, Identifiable {
    enum Kind: String { case plan, actual }
    var kind: Kind
    var sourceID: UUID
    var start: Date
    var end: Date
    var title: String
    var id: String { "\(kind.rawValue)-\(sourceID)-\(start.timeIntervalSinceReferenceDate)" }
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct TimelineMoveReceipt {
    var source: TimelineSessionReference
    var moved: TimelineSessionReference
    var detachedPlan: ScheduledEvent?
    var associationChanges: [TimelineAssociationReceipt.Change] = []
}

enum TimelineSessionInteractionError: LocalizedError {
    case missingRecord, changedRecord, invalidTime, alreadyLinked(String), saveFailed
    var errorDescription: String? {
        switch self {
        case .missingRecord: "This session or plan no longer exists. Refresh the calendar and try again."
        case .changedRecord: "This record changed. Refresh the calendar before trying again."
        case .invalidTime: "The session must have a valid start and end time."
        case let .alreadyLinked(title): "\(title) is already linked to another plan."
        case .saveFailed: "The change could not be saved. Please try again."
        }
    }
}

/// One draggable session inside a day column: where it sits in the column's
/// coordinate space, and the part of it visible on that day.
struct TimelineSessionTarget: Equatable {
    var reference: TimelineSessionReference
    var frame: CGRect
    var visibleStart: Date
}

enum TimelineSessionHitArea {
    /// 16pt at Day's 72pt/hour scale: a total 13m20s target in every view.
    /// Keep the existing top anchor, and never shrink the visible block.
    static func height(visualHeight: CGFloat, hourHeight: CGFloat) -> CGFloat {
        max(visualHeight, 16 * hourHeight / 72)
    }
}

enum TimelineSessionTargetLookup {
    /// The topmost session under `point`: later targets are drawn on top.
    static func target(at point: CGPoint, in targets: [TimelineSessionTarget]) -> TimelineSessionTarget? {
        targets.last { $0.frame.contains(point) }
    }
}

enum TimelineSessionDragPolicy {
    static func snappedStart(on day: Date, y: Double, hourHeight: Double, grabOffset: TimeInterval, calendar: Calendar) -> Date {
        let seconds = y / max(hourHeight, 1) * 3600 - grabOffset
        let minutes = Int((seconds / 300).rounded()) * 5
        return calendar.date(byAdding: .minute, value: minutes, to: calendar.startOfDay(for: day)) ?? day
    }
}

enum PlannedOccurrenceComparisonPolicy {
    static func uniqueSnapshots(_ sessions: [ActualSession]) -> [ActualSession] {
        var seen: [UUID: [Date]] = [:]
        return sessions.filter { session in
            guard let eventID = session.linkedScheduledEventId, let start = session.plannedOccurrenceStartTime else { return true }
            if seen[eventID, default: []].contains(where: { abs($0.timeIntervalSince(start)) < 1 }) { return false }
            seen[eventID, default: []].append(start)
            return true
        }
    }
}
