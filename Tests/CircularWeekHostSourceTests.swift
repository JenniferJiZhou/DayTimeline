import Foundation

@main
enum CircularWeekHostSourceTests {
    static func main() throws {
        let ios = try String(
            contentsOfFile: "Views/CircularWeekTimelineHost+iOS.swift",
            encoding: .utf8
        )
        let mac = try String(
            contentsOfFile: "Views/CircularWeekTimelineHost+macOS.swift",
            encoding: .utf8
        )

        assert(ios.contains("private let bodyScrollView"))
        assert(ios.contains("UIScrollView"))
        assert(mac.contains("private let bodyScrollView"))
        assert(mac.contains("NSScrollView"))
        assert(!ios.contains("UICollectionView"))
        assert(!mac.contains("NSCollectionView"))
        assert(!ios.contains("reloadData"))
        assert(!mac.contains("reloadData"))
        assert(ios.contains("CircularWeekCarouselPolicy.release"))
        assert(mac.contains("CircularWeekCarouselPolicy.release"))
    }
}
