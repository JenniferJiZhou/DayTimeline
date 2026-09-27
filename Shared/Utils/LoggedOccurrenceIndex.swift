import Foundation

enum PlannedEventOccurrenceMatchPolicy {
    private static let timestampTolerance: TimeInterval = 1

    static func matches(
        loggedEventID: UUID?,
        loggedOccurrenceStart: Date?,
        eventID: UUID,
        occurrenceStart: Date
    ) -> Bool {
        guard loggedEventID == eventID,
              let loggedOccurrenceStart
        else {
            return false
        }

        return abs(loggedOccurrenceStart.timeIntervalSince(occurrenceStart)) <= timestampTolerance
    }
}

/// Answers "has this planned occurrence been logged?" without scanning every
/// actual session. Sessions are grouped by the planned event they were logged
/// against, so a lookup only compares against that event's logged starts, using
/// the same tolerance as `PlannedEventOccurrenceMatchPolicy`.
struct LoggedOccurrenceIndex {
    private var loggedStartsByEventID: [UUID: [Date]] = [:]

    init(links: [(eventID: UUID?, occurrenceStart: Date?)]) {
        for link in links {
            guard let eventID = link.eventID, let occurrenceStart = link.occurrenceStart else { continue }
            loggedStartsByEventID[eventID, default: []].append(occurrenceStart)
        }
    }

    func contains(eventID: UUID, occurrenceStart: Date) -> Bool {
        guard let loggedStarts = loggedStartsByEventID[eventID] else { return false }
        return loggedStarts.contains { loggedStart in
            PlannedEventOccurrenceMatchPolicy.matches(
                loggedEventID: eventID,
                loggedOccurrenceStart: loggedStart,
                eventID: eventID,
                occurrenceStart: occurrenceStart
            )
        }
    }
}
