import Foundation

// Edits made while the week view shows its list must still refresh the
// timeline's cached working set, so the contentRevision observer cannot live
// inside the timeline branch of the displayMode switch (that branch is not in
// the hierarchy in list mode, and .onChange does not fire on re-insertion).
@main
enum WeekDisplayModeRefreshSourceTests {
    static func main() throws {
        let week = try String(
            contentsOfFile: "Views/WeekTimelineView.swift",
            encoding: .utf8
        )
        func section(from start: String, to end: String) -> String {
            guard let s = week.range(of: start),
                  let e = week.range(of: end, range: s.upperBound..<week.endIndex)
            else { fatalError("missing section \(start)") }
            return String(week[s.upperBound..<e.lowerBound])
        }
        let body = section(
            from: "struct WeekTimelineView: View {",
            to: "    private var header: some View {"
        )
        let timeline = section(
            from: "    private var circularTimelineContent: some View {",
            to: "    private var circularTimelinePages:"
        )
        precondition(body.contains(".onChange(of: store.contentRevision)"),
                     "WeekTimelineView.body must observe contentRevision")
        precondition(!timeline.contains("store.contentRevision"),
                     "the timeline branch must not own the contentRevision observer")
        precondition(week.components(separatedBy: ".onChange(of: store.contentRevision)").count == 2,
                     "exactly one contentRevision observer")
        let appear = section(from: "            initializeCircularTimelineIfNeeded()", to: "        }")
        precondition(appear.contains("showFocusedWeekInCircularTimeline()"),
                     "returning to the timeline must show the week chosen while list mode was showing")
        print("ok")
    }
}
