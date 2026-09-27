import Foundation

@main
enum FocusAppBlockingPolicyTests {
    static func main() {
        assert(
            FocusAppBlockingPolicy.decision(
                timerKind: .focus,
                timerState: .running,
                isEnabled: true,
                pauseBehavior: .unblock,
                isAuthorized: true
            ) == .shield
        )

        assert(
            FocusAppBlockingPolicy.decision(
                timerKind: .focus,
                timerState: .paused,
                isEnabled: true,
                pauseBehavior: .unblock,
                isAuthorized: true
            ) == .clear
        )

        assert(
            FocusAppBlockingPolicy.decision(
                timerKind: .focus,
                timerState: .paused,
                isEnabled: true,
                pauseBehavior: .keepBlocking,
                isAuthorized: true
            ) == .shield
        )

        for timerKind in ActiveTimerMode.allCases {
            for timerState in [FocusTimerState.idle, .completed] {
                assert(
                    FocusAppBlockingPolicy.decision(
                        timerKind: timerKind,
                        timerState: timerState,
                        isEnabled: true,
                        pauseBehavior: .keepBlocking,
                        isAuthorized: true
                    ) == .clear
                )
            }
        }

        assert(
            FocusAppBlockingPolicy.decision(
                timerKind: .regular,
                timerState: .running,
                isEnabled: true,
                pauseBehavior: .keepBlocking,
                isAuthorized: true
            ) == .clear
        )

        assert(
            FocusAppBlockingPolicy.decision(
                timerKind: .focus,
                timerState: .running,
                isEnabled: false,
                pauseBehavior: .keepBlocking,
                isAuthorized: true
            ) == .clear
        )

        assert(
            FocusAppBlockingPolicy.decision(
                timerKind: .focus,
                timerState: .running,
                isEnabled: true,
                pauseBehavior: .keepBlocking,
                isAuthorized: false
            ) == .clear
        )
    }
}
