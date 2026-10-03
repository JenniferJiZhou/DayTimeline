import Foundation

// "Today" must roll over at midnight even when no data changes: RootView turns
// the system's day-change notification into a time-context refresh, on the main
// queue because the notification can arrive on any thread.
@main
enum DayRolloverSourceTests {
    static func main() throws {
        let root = try String(contentsOfFile: "Views/RootView.swift", encoding: .utf8)
        guard let start = root.range(of: "publisher(for: .NSCalendarDayChanged)") else {
            preconditionFailure("RootView must observe NSCalendarDayChanged")
        }
        let handler = String(root[start.upperBound...].prefix(200))
        precondition(handler.contains(".receive(on: DispatchQueue.main)"),
                     "the day-change notification must be handled on the main queue")
        precondition(handler.contains("store.invalidateDeadlineProjection()"),
                     "a day change must refresh the store's time context")
        print("ok")
    }
}
