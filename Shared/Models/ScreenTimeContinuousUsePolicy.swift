import Foundation

struct ScreenTimeContinuousUseConfiguration: Equatable {
    let targetMinutes: Int
    let graceMinutes: Int

    var seedThresholdMinutes: Int { 1 }
    var remainingThresholdMinutes: Int { targetMinutes - seedThresholdMinutes }
    var sessionDurationMinutes: Int { remainingThresholdMinutes + graceMinutes }
    var totalWindowMinutes: Int { targetMinutes + graceMinutes }
}

enum ScreenTimeContinuousUseMonitoringDecision: Equatable {
    case stop
    case armSeed
}

enum ScreenTimeContinuousUsePolicy {
    static let defaultTargetMinutes = 30
    static let defaultGraceMinutes = 5
    static let targetRange = 15...120
    static let graceRange = 1...15

    static func normalized(
        targetMinutes: Int,
        graceMinutes: Int
    ) -> ScreenTimeContinuousUseConfiguration {
        ScreenTimeContinuousUseConfiguration(
            targetMinutes: min(max(targetMinutes, targetRange.lowerBound), targetRange.upperBound),
            graceMinutes: min(max(graceMinutes, graceRange.lowerBound), graceRange.upperBound)
        )
    }

    static func decision(
        enabled: Bool,
        isAuthorized: Bool,
        selectedApplicationCount: Int
    ) -> ScreenTimeContinuousUseMonitoringDecision {
        guard enabled, isAuthorized, selectedApplicationCount > 0 else {
            return .stop
        }
        return .armSeed
    }
}
