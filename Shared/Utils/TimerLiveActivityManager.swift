#if os(iOS)
import ActivityKit
import Foundation
import OSLog
import SwiftData
import UIKit

@MainActor
enum TimerLiveActivityCommandCenter {
    static var modelContainer: ModelContainer?

    static func togglePause(timerID: String) async {
        guard let context = modelContainer?.mainContext,
              let timer = fetchTimer(id: timerID),
              timer.focusState == .running || timer.focusState == .paused
        else {
            return
        }

        if timer.mode == .focus {
            let action: SharedFocusSessionAction = timer.focusState == .paused ? .resume : .pause
            SharedFocusCoordinator.transition(timer, action: action, in: context)
        } else {
            timer.togglePause(at: Date())
            save()
        }
        FocusAppBlockingCoordinator.reconcile(timer: timer)
        await TimerLiveActivityManager.reconcile(
            timer: timer,
            title: TimerLiveActivityManager.displayTitle(for: timer),
            symbolName: TimerLiveActivityManager.fallbackSymbolName(for: timer)
        )
    }

    static func finish(timerID: String) async {
        guard let context = modelContainer?.mainContext,
              let timer = fetchTimer(id: timerID),
              timer.focusState != .completed
        else {
            return
        }

        if timer.mode == .focus {
            SharedFocusCoordinator.transition(timer, action: .finish, in: context)
        } else {
            timer.complete(at: Date())
            save()
        }
        FocusAppBlockingCoordinator.reconcile(timer: timer)
        await TimerLiveActivityManager.end(timerID: timerID)
    }

    private static func fetchTimer(id: String) -> PersistedActiveTimer? {
        guard let modelContainer else {
            return nil
        }

        var descriptor = FetchDescriptor<PersistedActiveTimer>()
        descriptor.predicate = #Predicate { $0.idValue == id }
        descriptor.fetchLimit = 1
        return try? modelContainer.mainContext.fetch(descriptor).first
    }

    private static func save() {
        do {
            try modelContainer?.mainContext.save()
        } catch {
            assertionFailure("Unable to save a Live Activity timer command: \(error)")
        }
    }
}

@MainActor
enum TimerLiveActivityManager {
    private static let log = Logger(subsystem: "DayTimeline", category: "TimerLiveActivity")

    static func reconcile(
        timer: PersistedActiveTimer?,
        title: String? = nil,
        symbolName: String? = nil
    ) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return
        }

        guard let timer,
              timer.focusState == .running || timer.focusState == .paused
        else {
            await endAll()
            return
        }

        for activity in Activity<TimerActivityAttributes>.activities
        where activity.attributes.timerID != timer.idValue {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        // Ending another activity can suspend this task. Recheck both timer
        // state and current activities after that suspension before creating.
        guard timer.focusState == .running || timer.focusState == .paused else { return }
        let matchingActivity = Activity<TimerActivityAttributes>.activities.first {
            $0.attributes.timerID == timer.idValue
        }

        let content = ActivityContent(
            state: contentState(for: timer),
            staleDate: staleDate(for: timer),
            relevanceScore: 100
        )

        if let matchingActivity {
            await matchingActivity.update(content)
            return
        }

        let attributes = TimerActivityAttributes(
            timerID: timer.idValue,
            title: title ?? displayTitle(for: timer),
            symbolName: symbolName ?? fallbackSymbolName(for: timer),
            timerMode: timer.focusMode.rawValue,
            accentColorName: timer.categoryColorName
        )

        let isActive = UIApplication.shared.applicationState == .active
        _ = StartupPerformance.measure("LiveActivity.creation.active=\(isActive)") {
            LiveActivityRequestGate.attempt(isApplicationActive: isActive) {
                try Activity.request(
                    attributes: attributes,
                    content: content,
                    pushType: nil
                )
            } onFailure: { error in
                log.notice("Timer Live Activity request refused: \(String(describing: error), privacy: .private)")
            }
        }
    }

    static func end(timerID: String) async {
        for activity in Activity<TimerActivityAttributes>.activities
        where activity.attributes.timerID == timerID {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func endAll() async {
        for activity in Activity<TimerActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func displayTitle(for timer: PersistedActiveTimer) -> String {
        for candidate in [
            timer.linkedTaskTitleSnapshot,
            timer.title,
            timer.categoryName,
        ] {
            if let candidate,
               !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return CategoryNameFormatting.title(candidate, categoryName: timer.categoryName)
            }
        }

        return timer.mode == .focus ? "Focus" : "Timer"
    }

    static func fallbackSymbolName(for timer: PersistedActiveTimer) -> String {
        if let categorySymbolName = timer.categorySymbolName,
           !categorySymbolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return categorySymbolName
        }

        return timer.focusMode == .countdown ? "hourglass" : "timer"
    }

    private static func contentState(for timer: PersistedActiveTimer) -> TimerActivityAttributes.ContentState {
        let now = Date()
        let elapsed = timer.elapsedSeconds(at: now)

        if timer.focusState == .paused {
            let frozen = timer.focusMode == .countdown
                ? (timer.remainingSeconds(at: now) ?? 0)
                : elapsed
            return .init(
                timerState: timer.stateRawValue,
                displayStartDate: nil,
                displayEndDate: nil,
                frozenSeconds: frozen
            )
        }

        switch timer.focusMode {
        case .stopwatch:
            return .init(
                timerState: timer.stateRawValue,
                displayStartDate: now.addingTimeInterval(-elapsed),
                displayEndDate: nil,
                frozenSeconds: elapsed
            )
        case .countdown:
            let remaining = timer.remainingSeconds(at: now) ?? 0
            return .init(
                timerState: timer.stateRawValue,
                displayStartDate: nil,
                displayEndDate: now.addingTimeInterval(remaining),
                frozenSeconds: remaining
            )
        }
    }

    private static func staleDate(for timer: PersistedActiveTimer) -> Date? {
        guard timer.focusMode == .countdown,
              timer.focusState == .running,
              let remaining = timer.remainingSeconds(at: Date())
        else {
            return nil
        }

        return Date().addingTimeInterval(remaining)
    }
}
#endif
