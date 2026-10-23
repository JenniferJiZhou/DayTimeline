import Foundation

/// Offsets from the session start keep annotations attached when a session moves.
struct ActualOffTaskRange: Codable, Hashable {
    var start: TimeInterval
    var end: TimeInterval
    /// Per-range overrides retain distinct degrees when capture records merge.
    var intensity: Double? = nil
}

struct OffTaskBand: Hashable {
    var start: Double
    var end: Double
    var intensity: Double = ActualOffTask.legacyIntensity

    var cellSize: Double { 3 + 14 * ActualOffTask.clampedIntensity(intensity) }
}

struct ActualOffTask: Codable, Hashable {
    enum Mode: String, Codable, CaseIterable { case whole, partial }
    var mode: Mode
    var ranges: [ActualOffTaskRange] = []
    /// Missing in legacy JSON; keep the original 7pt checkerboard unchanged.
    var intensity: Double? = nil
    static let legacyIntensity = 2.0 / 7.0

    static func clampedIntensity(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : legacyIntensity
    }

    var resolvedIntensity: Double {
        let inherited = Self.clampedIntensity(intensity ?? Self.legacyIntensity)
        return mode == .partial
            ? ranges.map { Self.clampedIntensity($0.intensity ?? inherited) }.max() ?? inherited
            : inherited
    }

    func settingIntensity(_ value: Double) -> Self {
        var result = self
        result.intensity = Self.clampedIntensity(value)
        result.ranges = ranges.map { .init(start: $0.start, end: $0.end) }
        return result
    }

    func addingRange(duration: TimeInterval) -> Self {
        guard duration.isFinite, duration > 0 else { return self }
        let latestEnd = ranges.map(\.end).filter(\.isFinite).max() ?? 0
        let start = latestEnd < duration ? max(0, latestEnd) : 0
        var result = self
        result.ranges.append(.init(start: start, end: min(duration, start + 600), intensity: resolvedIntensity))
        return result
    }

    func isValid(duration: TimeInterval) -> Bool {
        guard duration.isFinite, duration > 0, intensity?.isFinite != false else { return false }
        return mode == .whole || (!ranges.isEmpty && ranges.allSatisfy {
            $0.start.isFinite && $0.end.isFinite && $0.start >= 0 && $0.start < $0.end && $0.end <= duration
                && $0.intensity?.isFinite != false
        })
    }

    func normalized(duration: TimeInterval) -> Self? {
        guard duration.isFinite, duration > 0 else { return nil }
        let storedIntensity = intensity.map(Self.clampedIntensity)
        let inherited = storedIntensity ?? Self.legacyIntensity
        if mode == .whole { return inherited > 0 ? Self(mode: .whole, intensity: storedIntensity) : nil }
        let clipped = ranges.compactMap { range -> ActualOffTaskRange? in
            guard range.start.isFinite, range.end.isFinite else { return nil }
            let start = max(0, range.start), end = min(duration, range.end)
            let degree = Self.clampedIntensity(range.intensity ?? inherited)
            return start < end && degree > 0
                ? .init(start: start, end: end, intensity: degree == inherited ? nil : degree) : nil
        }
        // Split at every boundary so a stronger overlap does not spread into
        // the weaker range's non-overlapping minutes.
        let boundaries = Set(clipped.flatMap { [$0.start, $0.end] }).sorted()
        var merged: [ActualOffTaskRange] = []
        for (start, end) in zip(boundaries, boundaries.dropFirst()) {
            guard let degree = clipped.filter({ $0.start < end && $0.end > start })
                .map({ $0.intensity ?? inherited }).max() else { continue }
            let override = degree == inherited ? nil : degree
            if let last = merged.last, last.end == start, last.intensity == override {
                merged[merged.count - 1].end = end
            } else { merged.append(.init(start: start, end: end, intensity: override)) }
        }
        return merged.isEmpty ? nil : Self(mode: .partial, ranges: merged, intensity: storedIntensity)
    }

    func bands(sessionStart: Date, sessionEnd: Date, visibleStart: Date, visibleEnd: Date) -> [OffTaskBand] {
        let start = max(sessionStart, visibleStart), end = min(sessionEnd, visibleEnd)
        guard start < end, let normalized = normalized(duration: sessionEnd.timeIntervalSince(sessionStart)) else { return [] }
        let ranges = normalized.mode == .whole
            ? [ActualOffTaskRange(start: 0, end: sessionEnd.timeIntervalSince(sessionStart))]
            : normalized.ranges
        let duration = end.timeIntervalSince(start)
        return ranges.compactMap { range in
            let lower = max(start, sessionStart.addingTimeInterval(range.start))
            let upper = min(end, sessionStart.addingTimeInterval(range.end))
            return lower < upper ? OffTaskBand(start: lower.timeIntervalSince(start) / duration,
                end: upper.timeIntervalSince(start) / duration,
                intensity: range.intensity ?? normalized.intensity ?? Self.legacyIntensity) : nil
        }
    }

    var storedValue: String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decode(_ value: String?) -> Self? {
        guard let data = value?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}
