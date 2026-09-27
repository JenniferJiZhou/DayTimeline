import Foundation

enum SelectedTimelineItem: Identifiable, Equatable {
    case scheduledEvent(UUID, occurrence: ScheduledOccurrenceContext?)
    case actualSession(UUID)

    var id: String {
        switch self {
        case let .scheduledEvent(id, occurrence):
            if let occurrence {
                "scheduled-\(id.uuidString)-\(occurrence.startTime.timeIntervalSinceReferenceDate)"
            } else {
                "scheduled-\(id.uuidString)"
            }
        case let .actualSession(id):
            "actual-\(id.uuidString)"
        }
    }
}

struct ScheduledOccurrenceContext: Equatable, Hashable {
    var startTime: Date
    var endTime: Date
}
