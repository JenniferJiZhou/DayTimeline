import CoreGraphics
import Foundation

// The Mac week column resolves taps, drags and drops to sessions by position:
// the topmost block under the point wins, and empty time resolves to nothing
// so it passes through to click-to-create.

@main
enum TimelineSessionTargetLookupTests {
    static func main() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func target(_ title: String, _ frame: CGRect) -> TimelineSessionTarget {
            TimelineSessionTarget(
                reference: TimelineSessionReference(kind: .actual, sourceID: UUID(), start: start, end: start.addingTimeInterval(1800), title: title),
                frame: frame, visibleStart: start
            )
        }
        let lower = target("lower", CGRect(x: 6, y: 100, width: 40, height: 56))
        let upper = target("upper", CGRect(x: 6, y: 130, width: 40, height: 56))
        let side = target("side", CGRect(x: 50, y: 100, width: 40, height: 28))
        let targets = [lower, upper, side]

        precondition(TimelineSessionTargetLookup.target(at: CGPoint(x: 20, y: 110), in: targets) == lower)
        precondition(TimelineSessionTargetLookup.target(at: CGPoint(x: 20, y: 140), in: targets) == upper,
                     "where blocks overlap, the one drawn later is on top")
        precondition(TimelineSessionTargetLookup.target(at: CGPoint(x: 60, y: 110), in: targets) == side)
        precondition(TimelineSessionTargetLookup.target(at: CGPoint(x: 20, y: 300), in: targets) == nil,
                     "empty time resolves to no session")
        precondition(TimelineSessionTargetLookup.target(at: CGPoint(x: 47, y: 110), in: targets) == nil,
                     "the gap between lanes is empty time")
        precondition(TimelineSessionTargetLookup.target(at: .zero, in: []) == nil)
        print("TimelineSessionTargetLookup tests passed")
    }
}
