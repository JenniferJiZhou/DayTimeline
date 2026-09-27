import Foundation

@main
enum CircularWeekAcceptanceSourceTests {
    static func main() throws {
        let week = try String(
            contentsOfFile: "Views/WeekTimelineView.swift",
            encoding: .utf8
        )
        let ios = try String(
            contentsOfFile: "Views/CircularWeekTimelineHost+iOS.swift",
            encoding: .utf8
        )
        let mac = try String(
            contentsOfFile: "Views/CircularWeekTimelineHost+macOS.swift",
            encoding: .utf8
        )

        assert(ios.components(separatedBy: "private let bodyScrollView = UIScrollView").count == 2)
        assert(mac.components(separatedBy: "private let bodyScrollView = CircularWeekVerticalScrollView").count == 2)
        assert(!ios.contains("UICollectionView"))
        assert(!mac.contains("NSCollectionView"))
        assert(!ios.contains("reloadData"))
        assert(!mac.contains("reloadData"))
        assert(!week.contains("WeekVerticalScrollSink"))
        assert(!week.contains("WeekVerticalScrollBridge"))
        assert(!week.contains("VirtualWeekScroller"))
        assert(!week.contains("ProgressView"))
    }
}
