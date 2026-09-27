import Foundation

@main
enum FocusTimerCompletionPolicyTests {
    static func main() {
        let sharedID = "A1B2-C3D4"
        let localID = "LOCAL-123"

        let first = FocusTimerCompletionPolicy.originKey(
            sharedSessionID: sharedID,
            localTimerID: localID,
            segmentIndex: 0
        )
        let second = FocusTimerCompletionPolicy.originKey(
            sharedSessionID: sharedID,
            localTimerID: localID,
            segmentIndex: 1
        )

        assert(first == "focusTimer:A1B2-C3D4:0")
        assert(second == "focusTimer:A1B2-C3D4:1")
        assert(first != second)
        assert(
            FocusTimerCompletionPolicy.originKey(
                sharedSessionID: nil,
                localTimerID: localID,
                segmentIndex: 0
            ) == "focusTimer:LOCAL-123:0"
        )

        let existing = Set([first])
        assert(!FocusTimerCompletionPolicy.shouldInsert(originKey: first, existingOriginKeys: existing))
        assert(FocusTimerCompletionPolicy.shouldInsert(originKey: second, existingOriginKeys: existing))
    }
}
