import Foundation

@main
enum WeekDirectionalLoadingSourceTests {
    static func main() throws {
        let source = try String(
            contentsOfFile: "Views/WeekTimelineView.swift",
            encoding: .utf8
        )

        assert(source.contains("handleHorizontalIntent"))
        assert(source.contains("loadLogicalWeek"))
        assert(source.contains("CircularWeekWorkingSet<WeekTimelineBufferWeek>"))
        assert(!source.contains("WeekSnapshotWindowPolicy.requestedLogicalIndices"))
        assert(!source.contains("virtualWeekLoadingPage"))
    }
}
