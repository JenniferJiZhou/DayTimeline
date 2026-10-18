import Foundation

// The Mac week view gives each day column one drag layer instead of one
// native view and drop target per session (that made busy weeks slow to draw).
// iOS keeps one view per session: there a column-wide platform view could
// swallow taps on empty time on iOS 17 and would lift the whole column.

@main
enum WeekSessionDragLayerSourceTests {
    static func main() throws {
        let week = try String(contentsOfFile: "Views/WeekTimelineView.swift", encoding: .utf8)
        let interaction = try String(contentsOfFile: "Views/TimelineSessionInteraction.swift", encoding: .utf8)

        func section(_ text: String, from start: String, to end: String) -> String {
            guard let startRange = text.range(of: start) else { preconditionFailure("missing \(start)") }
            let tail = text[startRange.lowerBound...]
            guard let endRange = tail.range(of: end) else { return String(tail) }
            return String(tail[..<endRange.lowerBound])
        }

        let column = section(week, from: "private func dayColumn(", to: "private func sessionTargets(")
        let macLayer = section(column, from: "#if os(macOS)\n        .timelineSessionDragLayer(", to: "#else")
        precondition(macLayer.contains("isEnabled: actualSelection == nil"))
        let iosBlock = section(column, from: "#if os(iOS)", to: "#endif")
        precondition(iosBlock.contains(".timelineSessionDrag("), "iOS keeps one drag view per session")
        precondition(column.components(separatedBy: ".timelineSessionDrag(").count == 2,
                     "the per-session modifier is applied only in the iOS branch")
        precondition(column.contains("TimelineSessionLayerHighlight("),
                     "the Mac column draws the hover outline below the drag label and now line")

        let macSource = section(interaction, from: "private struct TimelineNativeDragSource: NSViewRepresentable", to: "#else")
        precondition(macSource.contains("override func hitTest("), "clicks outside sessions must pass through")
        precondition(macSource.contains("downTarget = target(at: point)"), "a click acts on the session it went down on")
        let layerAPI = section(interaction, from: "func timelineSessionDragLayer(", to: "func timelineSessionDrop(")
        precondition(layerAPI.contains("#endif"), "the column layer is macOS-only")
        print("WeekSessionDragLayerSource tests passed")
    }
}
