import Foundation

// Pins where the snap guard sits in both hosts: every release glide takes a
// token and its landing checks it, and on the Mac only a swipe that has been judged
// horizontal interrupts a snap (a vertical scroll during a snap leaves it be).

@main
enum CircularWeekSettleSourceTests {
    static func main() throws {
        let mac = try String(contentsOfFile: "Views/CircularWeekTimelineHost+macOS.swift", encoding: .utf8)
        let ios = try String(contentsOfFile: "Views/CircularWeekTimelineHost+iOS.swift", encoding: .utf8)

        let macSettle = section(of: mac, from: "private func settleHorizontalPosition(", to: "private func resetHorizontalTracking(")
        precondition(macSettle.contains("settleArbiter.begin(target:"))
        precondition(macSettle.contains("settleArbiter.finish(glideToken)"))

        let scroll = section(of: mac, from: "private func handleHorizontalScroll(", to: "private func scheduleMouseWheelFinish(")
        let began = section(of: scroll, from: "event.phase.contains(.began)", to: "let duration = max(")
        precondition(!began.contains("settleArbiter.interrupt"), "a new scroll must not interrupt before its axis is known")
        let rearm = section(of: scroll, from: "guard axis == .horizontal else {", to: "let normalizedX = CircularWeekCarouselPolicy.logicalVelocity(")
        precondition(rearm.contains("settleArbiter.interrupt()"))
        precondition(rearm.contains("stopGlide()"), "the new swipe starts from where the glide is on screen")
        precondition(rearm.contains("isTrackingHorizontally = true"))

        let iosSettle = section(of: ios, from: "private func settleHorizontalPosition(", to: "private func reportIntent(")
        precondition(iosSettle.contains("settleArbiter.begin(target:"))
        precondition(iosSettle.contains("settleArbiter.finish(glideToken)"))
        let iosBegan = section(of: ios, from: "case .began:", to: "case .changed:")
        precondition(iosBegan.contains("settleArbiter.interrupt()"))
        precondition(iosBegan.contains("stopGlide()"))
        for (name, source) in [("mac", mac), ("ios", ios)] {
            precondition(source.contains("CircularWeekCarouselPolicy.releaseTarget("), "\(name) must chain a second flick past the interrupted target")
            precondition(source.contains("CircularWeekGlide(from:"), "\(name) must glide, not snap")
            precondition(source.contains("advanceGlide(force: true)"), "\(name) must land a glide when the view leaves its window")
        }

        for source in [mac, ios] {
            let external = section(of: source, from: "func setExternalPosition(", to: "func apply(")
            precondition(external.contains("!settleArbiter.isSettling"), "a snap in flight owns the position")
        }
        print("CircularWeekSettleSource tests passed")
    }

    private static func section(of text: String, from start: String, to end: String) -> String {
        guard let startRange = text.range(of: start) else { preconditionFailure("missing \(start)") }
        let tail = text[startRange.lowerBound...]
        guard let endRange = tail.range(of: end) else { return String(tail) }
        return String(tail[..<endRange.lowerBound])
    }
}
