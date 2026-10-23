import Foundation
import SwiftData

// Compare the no-work launch checks with a full scan of the same synthetic
// history on the same host. The generous relative budget avoids a fixed device
// speed requirement while catching a regression back to history-sized work.
@main
enum AppCaptureBacklogTests {
    @MainActor static func main() throws {
        let selected = CommandLine.arguments.dropFirst().first
        if selected == nil || selected == "purge" { try expirySkipsUnrelatedHistory() }
        if selected == nil || selected == "unlock" { try unlockSkipsUnrelatedHistory() }
        if selected == nil || selected == "semantics" { try preservesExpiryAndOpenSessionRules() }
    }

    @MainActor private static func container() throws -> ModelContainer {
        let schema = Schema([PersistedAppCaptureTemplate.self, PersistedAppCaptureEvent.self, PersistedPendingAppSession.self])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
    }

    private static func session(state: PendingAppCaptureState, updatedAt: Date) -> PersistedPendingAppSession {
        PersistedPendingAppSession(templateId: UUID(), titleSnapshot: "Synthetic capture", symbolNameSnapshot: "timer", colorNameSnapshot: "blue", startAt: updatedAt.addingTimeInterval(-60), endAt: updatedAt, state: state, updatedAt: updatedAt)
    }

    @MainActor private static func expirySkipsUnrelatedHistory() throws {
        let store = try container()
        let reference = try seedHistoryAndMeasureFullScan(in: store)
        let reader = ModelContext(store)
        reader.autosaveEnabled = false
        let start = ContinuousClock.now
        let removed = try AppCaptureReconciler.purgeExpiredReviewSessions(in: reader)
        let elapsed = seconds(since: start)
        precondition(removed == 0)
        print("Expiry no-work=\(elapsed), full-history reference=\(reference)")
        precondition(elapsed < reference / 4, "Expiry check must avoid history-sized work when no review is expired")
        print("PASS: expiry check avoids history-sized work")
    }

    @MainActor private static func unlockSkipsUnrelatedHistory() throws {
        let store = try container()
        let reference = try seedHistoryAndMeasureFullScan(in: store)
        let reader = ModelContext(store)
        reader.autosaveEnabled = false
        let start = ContinuousClock.now
        let shouldEnd = try AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(in: reader)
        let elapsed = seconds(since: start)
        precondition(shouldEnd)
        print("Unlock no-work=\(elapsed), full-history reference=\(reference)")
        precondition(elapsed < reference / 4, "Unlock check must avoid history-sized work when no session is open")
        print("PASS: unlock check avoids history-sized work")
    }

    @MainActor private static func seedHistoryAndMeasureFullScan(in store: ModelContainer) throws -> TimeInterval {
        for _ in 0..<5_000 {
            store.mainContext.insert(session(state: .confirmed, updatedAt: .distantPast))
        }
        try store.mainContext.save()
        let reference = ModelContext(store)
        reference.autosaveEnabled = false
        let start = ContinuousClock.now
        let rows = try reference.fetch(FetchDescriptor<PersistedPendingAppSession>())
        precondition(rows.filter { $0.state == .open && $0.endAt == nil }.isEmpty)
        return seconds(since: start)
    }

    private static func seconds(since start: ContinuousClock.Instant) -> TimeInterval {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) + Double(duration.attoseconds) / 1e18
    }

    @MainActor private static func preservesExpiryAndOpenSessionRules() throws {
        let store = try container()
        let context = store.mainContext
        context.autosaveEnabled = false
        let now = Date.now
        let cutoff = now.addingTimeInterval(-AppCaptureReconciler.reviewRetentionDuration)
        let expired = session(state: .needsReview, updatedAt: cutoff)
        let legacy = session(state: .needsReview, updatedAt: cutoff.addingTimeInterval(-1))
        legacy.stateRawValue = "unknown-legacy-value"
        let recent = session(state: .needsReview, updatedAt: cutoff.addingTimeInterval(1))
        let ready = session(state: .ready, updatedAt: .distantPast)
        let open = session(state: .open, updatedAt: .distantPast)
        open.endAt = nil
        let event = PersistedAppCaptureEvent(templateId: expired.templateId, kind: .opened, titleSnapshot: "Synthetic capture", symbolNameSnapshot: "timer", colorNameSnapshot: "blue")
        expired.startEventId = event.id
        context.insert(event)
        [expired, legacy, recent, ready, open].forEach(context.insert)
        try context.save()
        let whileOpen = try AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(in: context)
        precondition(!whileOpen)
        let purged = try AppCaptureReconciler.purgeExpiredReviewSessions(in: context, at: now)
        precondition(purged == 2,
                     "Keep the inclusive retention boundary and unknown-state review fallback")
        let remaining = Set(try context.fetch(FetchDescriptor<PersistedPendingAppSession>()).map(\.id))
        precondition(remaining == Set([recent.id, ready.id, open.id]))
        let events = try context.fetchCount(FetchDescriptor<PersistedAppCaptureEvent>())
        precondition(events == 0)
        open.endAt = now
        try context.save()
        let afterEnd = try AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(in: context)
        precondition(afterEnd)
        let unsavedOpen = session(state: .open, updatedAt: now)
        unsavedOpen.endAt = nil
        context.insert(unsavedOpen)
        let withUnsavedOpen = try AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(in: context)
        precondition(!withUnsavedOpen, "An unsaved open session must still keep Live Activities alive")
        context.delete(unsavedOpen)
        let afterPendingDeletion = try AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(in: context)
        precondition(afterPendingDeletion, "A pending deletion must not keep Live Activities alive")
        print("PASS: expiry, linked-event deletion and open-session rules are preserved")
    }
}
