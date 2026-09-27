import Foundation

@main
enum ScreenTimeContinuousUsePolicyTests {
    static func main() {
        let defaults = ScreenTimeContinuousUsePolicy.normalized(
            targetMinutes: 30,
            graceMinutes: 5
        )
        assert(defaults.targetMinutes == 30)
        assert(defaults.graceMinutes == 5)
        assert(defaults.seedThresholdMinutes == 1)
        assert(defaults.remainingThresholdMinutes == 29)
        assert(defaults.sessionDurationMinutes == 34)
        assert(defaults.totalWindowMinutes == 35)

        let belowBounds = ScreenTimeContinuousUsePolicy.normalized(
            targetMinutes: 1,
            graceMinutes: -4
        )
        assert(belowBounds.targetMinutes == 15)
        assert(belowBounds.graceMinutes == 1)
        assert(belowBounds.remainingThresholdMinutes == 14)
        assert(belowBounds.sessionDurationMinutes == 15)
        assert(belowBounds.totalWindowMinutes == 16)

        let aboveBounds = ScreenTimeContinuousUsePolicy.normalized(
            targetMinutes: 999,
            graceMinutes: 99
        )
        assert(aboveBounds.targetMinutes == 120)
        assert(aboveBounds.graceMinutes == 15)
        assert(aboveBounds.remainingThresholdMinutes == 119)
        assert(aboveBounds.sessionDurationMinutes == 134)
        assert(aboveBounds.totalWindowMinutes == 135)

        assert(
            ScreenTimeContinuousUsePolicy.decision(
                enabled: true,
                isAuthorized: true,
                selectedApplicationCount: 2
            ) == .armSeed
        )
        assert(
            ScreenTimeContinuousUsePolicy.decision(
                enabled: false,
                isAuthorized: true,
                selectedApplicationCount: 2
            ) == .stop
        )
        assert(
            ScreenTimeContinuousUsePolicy.decision(
                enabled: true,
                isAuthorized: false,
                selectedApplicationCount: 2
            ) == .stop
        )
        assert(
            ScreenTimeContinuousUsePolicy.decision(
                enabled: true,
                isAuthorized: true,
                selectedApplicationCount: 0
            ) == .stop
        )
    }
}
