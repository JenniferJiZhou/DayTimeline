import Foundation

@main
enum WeekTimelinePageBandsSourceTests {
    static func main() throws {
        let source = try String(
            contentsOfFile: "Views/WeekTimelinePageBands.swift",
            encoding: .utf8
        )

        assert(source.contains("headerBand"))
        assert(source.contains("bodyBand"))
        assert(source.contains("footerBand"))
        assert(!source.contains("ScrollView(.vertical)"))
        assert(!source.contains("WeekVerticalScrollBridge"))
    }
}
