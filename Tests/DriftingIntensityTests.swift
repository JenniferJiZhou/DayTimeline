import Foundation

@main enum DriftingIntensityTests {
    static func main() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func bands(_ config: ActualOffTask) -> [OffTaskBand] {
            config.bands(sessionStart: start, sessionEnd: start.addingTimeInterval(1000),
                visibleStart: start, visibleEnd: start.addingTimeInterval(1000))
        }
        let legacy = ActualOffTask.decode(#"{"mode":"whole","ranges":[]}"#)!
        precondition(bands(legacy).first?.cellSize == 7, "Missing intensity must retain the original 7pt appearance")
        precondition(bands(legacy.settingIntensity(0)).isEmpty, "Zero must disable texture")
        precondition(bands(legacy.settingIntensity(0.5)).first?.cellSize == 10)
        precondition(bands(legacy.settingIntensity(1)).first?.cellSize == 17)
        precondition(bands(legacy.settingIntensity(-2)).isEmpty)
        precondition(bands(legacy.settingIntensity(2)).first?.cellSize == 17)
        for bad in [Double.nan, .infinity, -.infinity] {
            precondition(bands(legacy.settingIntensity(bad)).first?.cellSize == 7,
                "Invalid degree must never reach Canvas geometry")
        }
        let mixed = ActualOffTask(mode: .partial, ranges: [
            .init(start: 0, end: 600, intensity: 0.25),
            .init(start: 300, end: 900, intensity: 0.75)
        ])
        let normalized = mixed.normalized(duration: 1000)!
        precondition(normalized.ranges == [
            .init(start: 0, end: 300, intensity: 0.25),
            .init(start: 300, end: 900, intensity: 0.75)
        ], "Only overlapping minutes should use the stronger degree")
        precondition(normalized.resolvedIntensity == 0.75)
        let added = mixed.addingRange(duration: 3600)
        precondition(added.ranges.last == .init(start: 900, end: 1500, intensity: 0.75),
            "A new range must inherit the displayed degree, not the legacy base")
        precondition(Array(added.ranges.prefix(2)) == mixed.ranges,
            "Adding coverage must not overwrite existing mixed degrees")
        precondition(ActualOffTask.decode(normalized.storedValue) == normalized)
        let uniform = normalized.settingIntensity(0.5).normalized(duration: 1000)!
        precondition(uniform.ranges == [.init(start: 0, end: 900)])
        precondition(bands(uniform) == [.init(start: 0, end: 0.9, intensity: 0.5)])
        let clipped = normalized.normalized(duration: 500)!
        precondition(clipped.ranges.last == .init(start: 300, end: 500, intensity: 0.75))
        precondition(normalized.bands(sessionStart: start.addingTimeInterval(86400),
            sessionEnd: start.addingTimeInterval(87400), visibleStart: start.addingTimeInterval(86400),
            visibleEnd: start.addingTimeInterval(87400)) == bands(normalized))
        precondition(normalized.bands(sessionStart: start, sessionEnd: start.addingTimeInterval(1000),
            visibleStart: start.addingTimeInterval(500), visibleEnd: start.addingTimeInterval(1000))
            == [.init(start: 0, end: 0.8, intensity: 0.75)])
        print("PASS: legacy size, intensity roundtrip, zero, invalid input, overlap, move and clipping")
    }
}
