import Foundation

@main
enum PlannedEventReviewResolutionTests {
    static func main() {
        let eventID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let otherEventID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let occurrenceStart = Date(timeIntervalSinceReferenceDate: 800_000_000)

        assert(
            PlannedEventOccurrenceMatchPolicy.matches(
                loggedEventID: eventID,
                loggedOccurrenceStart: occurrenceStart.addingTimeInterval(0.000_4),
                eventID: eventID,
                occurrenceStart: occurrenceStart
            )
        )
        assert(
            !PlannedEventOccurrenceMatchPolicy.matches(
                loggedEventID: eventID,
                loggedOccurrenceStart: occurrenceStart.addingTimeInterval(2),
                eventID: eventID,
                occurrenceStart: occurrenceStart
            )
        )
        assert(
            !PlannedEventOccurrenceMatchPolicy.matches(
                loggedEventID: otherEventID,
                loggedOccurrenceStart: occurrenceStart,
                eventID: eventID,
                occurrenceStart: occurrenceStart
            )
        )

        let suiteName = "PlannedEventReviewResolutionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let reviewKey = "review-key"
        var tracker = PlannedEventReviewResolutionTracker()
        assert(tracker.begin(reviewKey))
        assert(tracker.isProcessing(reviewKey))
        assert(!tracker.begin(reviewKey))

        tracker.finish(reviewKey, didSave: false, defaults: defaults)
        assert(!tracker.isProcessing(reviewKey))
        assert(!PlannedEventReviewLedger.isLogged(reviewKey: reviewKey, defaults: defaults))
        assert(tracker.begin(reviewKey))

        tracker.finish(reviewKey, didSave: true, defaults: defaults)
        assert(!tracker.isProcessing(reviewKey))
        assert(PlannedEventReviewLedger.isLogged(reviewKey: reviewKey, defaults: defaults))
    }
}
