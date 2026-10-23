import Foundation
import SwiftData

@MainActor
enum AppCaptureReconciler {
    static let duplicateEventWindow: TimeInterval = 3
    static let reopenGraceDuration: TimeInterval = 10
    static let maximumAutomaticDuration: TimeInterval = 6 * 60 * 60
    static let reviewRetentionDuration: TimeInterval = 12 * 60 * 60

    @discardableResult
    static func recordEvent(
        template: PersistedAppCaptureTemplate,
        kind: AppCaptureEventKind,
        at occurredAt: Date = .now,
        source: AppCaptureEventSource = .shortcutsAutomation,
        in context: ModelContext
    ) throws -> PersistedAppCaptureEvent {
        let event = PersistedAppCaptureEvent(
            templateId: template.id,
            kind: kind,
            source: source,
            occurredAt: occurredAt,
            titleSnapshot: template.name,
            symbolNameSnapshot: template.symbolName,
            colorNameSnapshot: template.colorName,
            categoryIdSnapshot: template.categoryId,
            minimumDurationSecondsSnapshot: template.minimumDurationSeconds
        )
        context.insert(event)
        try reconcile(in: context, processedAt: occurredAt)
        return event
    }

    static func reconcile(
        in context: ModelContext,
        processedAt: Date = .now
    ) throws {
        try purgeExpiredReviewSessions(in: context, at: processedAt)

        let allEvents = try context.fetch(
            FetchDescriptor<PersistedAppCaptureEvent>()
        )
        let orderedEvents = allEvents.sorted {
            if $0.occurredAt != $1.occurredAt {
                return $0.occurredAt < $1.occurredAt
            }
            return $0.createdAt < $1.createdAt
        }
        var pendingSessions = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        )

        for event in orderedEvents where event.processedAt == nil {
            guard let kind = event.kind else {
                event.processedAt = processedAt
                continue
            }

            if isDuplicate(event, among: orderedEvents) {
                event.processedAt = processedAt
                continue
            }

            switch kind {
            case .opened:
                closeSessionsBeforeOpening(
                    event,
                    pendingSessions: &pendingSessions,
                    processedAt: processedAt
                )
                if let session = resumableSession(
                    for: event,
                    in: pendingSessions
                ) {
                    reopen(
                        session,
                        at: event.occurredAt,
                        processedAt: processedAt
                    )
                } else {
                    let session = makeOpenSession(from: event, processedAt: processedAt)
                    context.insert(session)
                    pendingSessions.append(session)
                }

            case .closed:
                if let session = latestOpenSession(
                    templateId: event.templateId,
                    in: pendingSessions
                ) {
                    close(
                        session,
                        with: event,
                        reason: .automation,
                        processedAt: processedAt
                    )
                } else {
                    let session = makeMissingStartSession(
                        from: event,
                        processedAt: processedAt
                    )
                    context.insert(session)
                    pendingSessions.append(session)
                }
            }

            event.processedAt = processedAt
        }

        try context.save()
    }

    static func markStaleOpenSessionsForReview(
        in context: ModelContext,
        at date: Date = .now
    ) throws {
        try purgeExpiredReviewSessions(in: context, at: date)

        let sessions = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        )
        var didChange = false

        for session in sessions where session.state == .open && session.endAt == nil {
            guard date.timeIntervalSince(session.startAt) > maximumAutomaticDuration else {
                continue
            }
            session.state = .needsReview
            session.warning = .missingStop
            session.updatedAt = date
            didChange = true
        }

        if didChange {
            try context.save()
        }
    }

    @discardableResult
    static func closeOpenSessionsForDeviceLock(
        in context: ModelContext,
        at date: Date = .now
    ) throws -> Int {
        let sessions = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        ).filter {
            $0.state == .open && $0.endAt == nil
        }

        guard !sessions.isEmpty else {
            return 0
        }

        for session in sessions {
            let event = PersistedAppCaptureEvent(
                templateId: session.templateId,
                kind: .closed,
                source: .deviceLock,
                occurredAt: date,
                titleSnapshot: session.titleSnapshot,
                symbolNameSnapshot: session.symbolNameSnapshot,
                colorNameSnapshot: session.colorNameSnapshot,
                categoryIdSnapshot: session.categoryIdSnapshot,
                minimumDurationSecondsSnapshot: session.minimumDurationSecondsSnapshot,
                processedAt: date,
                createdAt: date
            )
            context.insert(event)
            close(
                session,
                at: date,
                endEventId: event.id,
                reason: .deviceLocked,
                forcedWarning: nil,
                processedAt: date,
                minimumDuration: session.minimumDurationSecondsSnapshot
            )
        }

        try context.save()
        return sessions.count
    }

    static func shouldEndLiveActivitiesAfterDeviceUnlock(
        in context: ModelContext
    ) throws -> Bool {
        let openState = PendingAppCaptureState.open.rawValue
        var descriptor = FetchDescriptor<PersistedPendingAppSession>(
            predicate: #Predicate { $0.stateRawValue == openState && $0.endAt == nil }
        )
        descriptor.fetchLimit = 1
        return try context.fetchCount(descriptor) == 0
    }

    @discardableResult
    static func deleteReviewSessions(
        ids: Set<UUID>,
        in context: ModelContext
    ) throws -> Int {
        guard !ids.isEmpty else { return 0 }

        let sessions = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>()
        )
        let reviews = sessions.filter {
            ids.contains($0.id) && $0.state == .needsReview
        }
        return try permanentlyDelete(reviews, in: context)
    }

    @discardableResult
    static func purgeExpiredReviewSessions(
        in context: ModelContext,
        at date: Date = .now
    ) throws -> Int {
        let cutoff = date.addingTimeInterval(-reviewRetentionDuration)
        // Unknown legacy states are interpreted as needsReview by the model.
        // Exclude the other known states to preserve that fallback in SQL.
        let nonReviewStates = [PendingAppCaptureState.open.rawValue,
                               PendingAppCaptureState.ready.rawValue,
                               PendingAppCaptureState.discarded.rawValue,
                               PendingAppCaptureState.confirmed.rawValue]
        let expiredReviews = try context.fetch(
            FetchDescriptor<PersistedPendingAppSession>(predicate: #Predicate {
                !nonReviewStates.contains($0.stateRawValue) && $0.updatedAt <= cutoff
            })
        )
        return try permanentlyDelete(expiredReviews, in: context)
    }

    private static func permanentlyDelete(
        _ sessions: [PersistedPendingAppSession],
        in context: ModelContext
    ) throws -> Int {
        guard !sessions.isEmpty else { return 0 }

        let linkedEventIDs = Set(
            sessions.flatMap { session in
                [session.startEventId, session.endEventId].compactMap { $0 }
            }
        )
        if !linkedEventIDs.isEmpty {
            let events = try context.fetch(
                FetchDescriptor<PersistedAppCaptureEvent>()
            )
            for event in events where linkedEventIDs.contains(event.id) {
                context.delete(event)
            }
        }

        sessions.forEach(context.delete)
        try context.save()
        return sessions.count
    }

    private static func isDuplicate(
        _ event: PersistedAppCaptureEvent,
        among orderedEvents: [PersistedAppCaptureEvent]
    ) -> Bool {
        orderedEvents.contains { candidate in
            guard candidate.id != event.id,
                  candidate.templateId == event.templateId,
                  candidate.kindRawValue == event.kindRawValue,
                  candidate.occurredAt <= event.occurredAt
            else {
                return false
            }

            let interval = event.occurredAt.timeIntervalSince(candidate.occurredAt)
            if interval >= 0, interval < duplicateEventWindow {
                if candidate.occurredAt != event.occurredAt {
                    return candidate.occurredAt < event.occurredAt
                }
                if candidate.createdAt != event.createdAt {
                    return candidate.createdAt < event.createdAt
                }
                return candidate.id.uuidString < event.id.uuidString
            }
            return false
        }
    }

    private static func closeSessionsBeforeOpening(
        _ event: PersistedAppCaptureEvent,
        pendingSessions: inout [PersistedPendingAppSession],
        processedAt: Date
    ) {
        let openSessions = pendingSessions.filter {
            $0.state == .open && $0.endAt == nil
        }

        for session in openSessions {
            let sameTemplate = session.templateId == event.templateId
            close(
                session,
                at: event.occurredAt,
                endEventId: event.id,
                reason: sameTemplate ? .reopenedWithoutClose : .switchedToAnotherTrackedApp,
                forcedWarning: sameTemplate ? .missingStop : nil,
                processedAt: processedAt,
                minimumDuration: session.minimumDurationSecondsSnapshot
            )
        }
    }

    private static func latestOpenSession(
        templateId: UUID,
        in sessions: [PersistedPendingAppSession]
    ) -> PersistedPendingAppSession? {
        sessions
            .filter {
                $0.templateId == templateId
                    && $0.state == .open
                    && $0.endAt == nil
            }
            .max { $0.startAt < $1.startAt }
    }

    private static func resumableSession(
        for event: PersistedAppCaptureEvent,
        in sessions: [PersistedPendingAppSession]
    ) -> PersistedPendingAppSession? {
        sessions
            .filter { session in
                guard session.templateId == event.templateId,
                      let endAt = session.endAt,
                      endAt <= event.occurredAt,
                      event.occurredAt.timeIntervalSince(endAt) <= reopenGraceDuration
                else {
                    return false
                }

                switch session.state {
                case .ready, .discarded:
                    return true
                case .needsReview:
                    return session.warning == .missingStop
                        && session.closeReasonRawValue
                            == AppCaptureCloseReason.reopenedWithoutClose.rawValue
                case .open, .confirmed:
                    return false
                }
            }
            .max { first, second in
                (first.endAt ?? .distantPast) < (second.endAt ?? .distantPast)
            }
    }

    private static func reopen(
        _ session: PersistedPendingAppSession,
        at reopenedAt: Date,
        processedAt: Date
    ) {
        session.endAt = nil
        session.endEventId = nil
        session.closeReasonRawValue = nil
        session.state = .open
        session.warning = nil
        session.updatedAt = max(processedAt, reopenedAt)
    }

    private static func makeOpenSession(
        from event: PersistedAppCaptureEvent,
        processedAt: Date
    ) -> PersistedPendingAppSession {
        PersistedPendingAppSession(
            templateId: event.templateId,
            titleSnapshot: event.titleSnapshot,
            symbolNameSnapshot: event.symbolNameSnapshot,
            colorNameSnapshot: event.colorNameSnapshot,
            categoryIdSnapshot: event.categoryIdSnapshot,
            minimumDurationSecondsSnapshot: event.minimumDurationSecondsSnapshot,
            startAt: event.occurredAt,
            state: .open,
            startEventId: event.id,
            createdAt: processedAt,
            updatedAt: processedAt
        )
    }

    private static func makeMissingStartSession(
        from event: PersistedAppCaptureEvent,
        processedAt: Date
    ) -> PersistedPendingAppSession {
        PersistedPendingAppSession(
            templateId: event.templateId,
            titleSnapshot: event.titleSnapshot,
            symbolNameSnapshot: event.symbolNameSnapshot,
            colorNameSnapshot: event.colorNameSnapshot,
            categoryIdSnapshot: event.categoryIdSnapshot,
            minimumDurationSecondsSnapshot: event.minimumDurationSecondsSnapshot,
            startAt: event.occurredAt,
            endAt: event.occurredAt,
            state: .needsReview,
            closeReason: .automation,
            warning: .missingStart,
            endEventId: event.id,
            createdAt: processedAt,
            updatedAt: processedAt
        )
    }

    private static func close(
        _ session: PersistedPendingAppSession,
        with event: PersistedAppCaptureEvent,
        reason: AppCaptureCloseReason,
        processedAt: Date
    ) {
        close(
            session,
            at: event.occurredAt,
            endEventId: event.id,
            reason: reason,
            forcedWarning: nil,
            processedAt: processedAt,
            minimumDuration: session.minimumDurationSecondsSnapshot
        )
    }

    private static func close(
        _ session: PersistedPendingAppSession,
        at endAt: Date,
        endEventId: UUID,
        reason: AppCaptureCloseReason,
        forcedWarning: AppCaptureWarning?,
        processedAt: Date,
        minimumDuration: TimeInterval
    ) {
        session.endAt = endAt
        session.endEventId = endEventId
        session.closeReasonRawValue = reason.rawValue
        session.updatedAt = processedAt

        if let forcedWarning {
            session.state = .needsReview
            session.warning = forcedWarning
            return
        }

        let duration = endAt.timeIntervalSince(session.startAt)
        if duration <= 0 {
            session.state = .needsReview
            session.warning = .nonPositiveDuration
        } else if duration < max(0, minimumDuration) {
            session.state = .discarded
            session.warning = .belowMinimumDuration
        } else if duration > maximumAutomaticDuration {
            session.state = .needsReview
            session.warning = .excessiveDuration
        } else {
            session.state = .ready
            session.warning = nil
        }
    }
}
