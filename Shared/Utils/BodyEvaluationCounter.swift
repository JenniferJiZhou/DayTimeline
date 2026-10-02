import Foundation

/// Temporary measurement scaffold for the @Observable migration: counts SwiftUI
/// body evaluations per view name so re-render counts can be compared before and
/// after each step. Active only in DEBUG builds with DAYTIMELINE_COUNT_BODIES=1;
/// a no-op otherwise. Removed once the migration is measured.
enum BodyEvaluationCounter {
    @discardableResult
    static func tick(_ name: String) -> Int {
        #if DEBUG
        guard isEnabled else { return 0 }
        lock.lock()
        defer { lock.unlock() }
        counts[name, default: 0] += 1
        return counts[name, default: 0]
        #else
        return 0
        #endif
    }

    static func snapshot() -> [String: Int] {
        #if DEBUG
        lock.lock()
        defer { lock.unlock() }
        return counts
        #else
        return [:]
        #endif
    }

    #if DEBUG
    private static let isEnabled = ProcessInfo.processInfo.environment["DAYTIMELINE_COUNT_BODIES"] == "1"
    private static let lock = NSLock()
    private static var counts: [String: Int] = [:]
    #endif
}
