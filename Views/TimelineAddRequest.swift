import Foundation

enum TimelineAddKind {
    case actual
    case scheduled

    static func forStartTime(_ startTime: Date, now: Date = .now) -> Self {
        startTime < now ? .actual : .scheduled
    }
}

struct TimelineAddRequest: Identifiable {
    let id = UUID()
    let kind: TimelineAddKind
    let startTime: Date
    let endTime: Date
}
