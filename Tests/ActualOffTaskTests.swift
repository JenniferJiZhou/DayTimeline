import Foundation

@main enum ActualOffTaskTests {
    static func main() throws {
        // A new-style exported record must retain its annotation on round trip;
        // older records without it must still decode.
        let category = LifeCategory(id: UUID(), name: "Read", symbolName: "book", colorName: "blue", sortOrder: 0)
        let session = ActualSession(id: UUID(), title: "Reading", category: category,
            startTime: Date(timeIntervalSince1970: 1_800_000_000),
            endTime: Date(timeIntervalSince1970: 1_800_003_600))
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let oldData = try encoder.encode(session)
        _ = try decoder.decode(ActualSession.self, from: oldData)
        var object = try JSONSerialization.jsonObject(with: oldData) as! [String: Any]
        object["offTask"] = ["mode": "whole", "ranges": []] as [String: Any]
        let annotated = try decoder.decode(ActualSession.self, from: JSONSerialization.data(withJSONObject: object))
        let restored = try JSONSerialization.jsonObject(with: encoder.encode(annotated)) as! [String: Any]
        precondition(restored["offTask"] != nil, "Actual record must preserve the whole-session annotation")
        let oldSession = try decoder.decode(ActualSession.self, from: oldData)
        precondition(oldSession.offTask == nil)
        let partial = ActualOffTask(mode: .partial, ranges: [
            ActualOffTaskRange(start: 1800, end: 3000),
            ActualOffTaskRange(start: 600, end: 1500),
            ActualOffTaskRange(start: 1200, end: 1800),
            ActualOffTaskRange(start: -60, end: 120),
            ActualOffTaskRange(start: 3500, end: 4000),
            ActualOffTaskRange(start: .nan, end: 500)
        ])
        let normalized = partial.normalized(duration: 3600)!
        precondition(normalized.ranges == [
            ActualOffTaskRange(start: 0, end: 120),
            ActualOffTaskRange(start: 600, end: 3000),
            ActualOffTaskRange(start: 3500, end: 3600)
        ], "overlaps must merge, out-of-session ends clip, invalid ranges drop")
        precondition(!partial.isValid(duration: 3600) && normalized.isValid(duration: 3600))
        precondition(ActualOffTask(mode: .partial).normalized(duration: 3600) == nil)
        precondition(ActualOffTask.decode(normalized.storedValue) == normalized)
        precondition(ActualOffTask.decode("broken") == nil)
        // A block clipped to a later day must only texture its visible intersection.
        let start = session.startTime
        let afterMidnight = ActualOffTask(mode: .partial, ranges: [.init(start: 1800, end: 2700)])
        let bands = afterMidnight.bands(sessionStart: start, sessionEnd: start.addingTimeInterval(3600),
            visibleStart: start.addingTimeInterval(1800), visibleEnd: start.addingTimeInterval(3600))
        precondition(bands == [.init(start: 0, end: 0.5)])
        let whole = ActualOffTask(mode: .whole)
        precondition(whole.bands(sessionStart: start, sessionEnd: session.endTime,
            visibleStart: start.addingTimeInterval(1800), visibleEnd: session.endTime) == [.init(start: 0, end: 1)])
        precondition(afterMidnight.bands(sessionStart: start.addingTimeInterval(86400),
            sessionEnd: session.endTime.addingTimeInterval(86400),
            visibleStart: start.addingTimeInterval(86400), visibleEnd: session.endTime.addingTimeInterval(86400)) == [.init(start: 0.5, end: 0.75)],
            "moving a session must move partial annotations with it")
        print("ActualOffTaskTests passed")
    }
}
