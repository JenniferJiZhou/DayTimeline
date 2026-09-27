import Foundation

enum FocusTimerState: String, Codable {
    case idle
    case running
    case paused
    case completed
}

enum FocusPauseBlockingBehavior: String, Codable, CaseIterable, Identifiable {
    case unblock
    case keepBlocking

    var id: Self { self }

    var title: String {
        switch self {
        case .unblock:
            "Unblock While Paused"
        case .keepBlocking:
            "Keep Blocking While Paused"
        }
    }
}

enum FocusAppBlockingDecision: Equatable {
    case shield
    case clear
}

enum FocusAppBlockingPolicy {
    static func decision(
        timerKind: ActiveTimerMode?,
        timerState: FocusTimerState?,
        isEnabled: Bool,
        pauseBehavior: FocusPauseBlockingBehavior,
        isAuthorized: Bool
    ) -> FocusAppBlockingDecision {
        guard isEnabled,
              isAuthorized,
              timerKind == .focus
        else {
            return .clear
        }

        switch timerState {
        case .running:
            return .shield
        case .paused where pauseBehavior == .keepBlocking:
            return .shield
        case .idle, .paused, .completed, .none:
            return .clear
        }
    }
}
