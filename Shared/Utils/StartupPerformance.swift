import Foundation
import OSLog

/// Debug timings contain stage names only, never session or task content.
enum StartupPerformance {
    private static let log = Logger(subsystem: "DayTimeline", category: "StartupPerformance")
    #if DEBUG
    private static let mirrorsToConsole = ProcessInfo.processInfo.environment[
        "DAYTIMELINE_STARTUP_DIAGNOSTICS"
    ] == "1"
    #endif

    static func begin(_ stage: String) -> ContinuousClock.Instant {
        #if DEBUG
        log.info("Begin \(stage, privacy: .public)")
        if mirrorsToConsole {
            FileHandle.standardError.write(Data("[StartupPerformance] Begin \(stage)\n".utf8))
        }
        #endif
        return .now
    }

    static func end(_ stage: String, since start: ContinuousClock.Instant) {
        #if DEBUG
        let duration = String(describing: start.duration(to: .now))
        log.info("End \(stage, privacy: .public) after \(duration, privacy: .public)")
        if mirrorsToConsole {
            FileHandle.standardError.write(Data("[StartupPerformance] End \(stage) after \(duration)\n".utf8))
        }
        #endif
    }

    static func measure<Value>(_ stage: String, _ operation: () throws -> Value) rethrows -> Value {
        let start = begin(stage)
        defer { end(stage, since: start) }
        return try operation()
    }
}
