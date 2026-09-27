import Foundation

// The index must agree with scanning every logged session through
// PlannedEventOccurrenceMatchPolicy, which is what the calendar store did before.
private func scanMatches(
    _ links: [(eventID: UUID?, occurrenceStart: Date?)],
    eventID: UUID,
    occurrenceStart: Date
) -> Bool {
    links.contains { link in
        PlannedEventOccurrenceMatchPolicy.matches(
            loggedEventID: link.eventID,
            loggedOccurrenceStart: link.occurrenceStart,
            eventID: eventID,
            occurrenceStart: occurrenceStart
        )
    }
}

@main
enum LoggedOccurrenceIndexTests {
    static func main() {
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let eventA = UUID(), eventB = UUID(), unlogged = UUID()
        let links: [(eventID: UUID?, occurrenceStart: Date?)] = [
            (eventA, base),
            (eventA, base.addingTimeInterval(86_400)),
            (eventB, base.addingTimeInterval(3_600)),
            (nil, base),            // unlinked session
            (eventB, nil),          // linked without an occurrence start
        ]
        let index = LoggedOccurrenceIndex(links: links)

        // Boundary cases around the one-second tolerance.
        let probes: [(UUID, Date)] = [
            (eventA, base),
            (eventA, base.addingTimeInterval(1)),
            (eventA, base.addingTimeInterval(-1)),
            (eventA, base.addingTimeInterval(1.5)),
            (eventA, base.addingTimeInterval(86_400)),
            (eventA, base.addingTimeInterval(3_600)),
            (eventB, base.addingTimeInterval(3_600)),
            (eventB, base),
            (unlogged, base),
        ]
        for (eventID, start) in probes {
            precondition(
                index.contains(eventID: eventID, occurrenceStart: start)
                    == scanMatches(links, eventID: eventID, occurrenceStart: start),
                "Index disagrees with a full scan for \(eventID) at \(start)"
            )
        }
        precondition(index.contains(eventID: eventA, occurrenceStart: base))
        precondition(!index.contains(eventID: eventA, occurrenceStart: base.addingTimeInterval(1.5)))
        precondition(!index.contains(eventID: unlogged, occurrenceStart: base))

        // Randomized agreement over many sessions.
        var generator = SystemRandomNumberGenerator()
        let events = (0..<40).map { _ in UUID() }
        var randomLinks: [(eventID: UUID?, occurrenceStart: Date?)] = []
        for _ in 0..<2_000 {
            let eventID: UUID? = Int.random(in: 0..<10, using: &generator) == 0 ? nil : events.randomElement(using: &generator)
            let start: Date? = base.addingTimeInterval(Double(Int.random(in: 0..<500, using: &generator)) * 1_800)
            randomLinks.append((eventID, start))
        }
        let randomIndex = LoggedOccurrenceIndex(links: randomLinks)
        for _ in 0..<5_000 {
            let eventID = events.randomElement(using: &generator)!
            let offset = Double(Int.random(in: 0..<500, using: &generator)) * 1_800 + Double.random(in: -2...2, using: &generator)
            let start = base.addingTimeInterval(offset)
            precondition(
                randomIndex.contains(eventID: eventID, occurrenceStart: start)
                    == scanMatches(randomLinks, eventID: eventID, occurrenceStart: start),
                "Randomized index disagreement"
            )
        }
        print("LoggedOccurrenceIndex tests passed")
    }
}
