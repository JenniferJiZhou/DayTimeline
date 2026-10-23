import Foundation

// RootView presents automatic cards (Log Actual review, App Capture inbox) one
// at a time. Presenting the next one while the previous sheet is still
// animating out could drop it or leave it ignoring taps, so the root sheet
// counts as on screen until its dismissal finishes. This replays the review
// flow through the gate: no card may be requested while a dismissal is in
// flight, and the next one is requested exactly once after it.

private struct RootModel {
    var gate = SheetHandoffGate()
    var hasActiveSheet = false
    var presentations = 0
    var pendingToken: Int?

    var isBlocked: Bool { hasActiveSheet || gate.isSheetOnScreen }

    // schedulePlannedEventReviewIfNeeded: a candidate check only presents
    // while nothing blocks it.
    mutating func candidateCheck() {
        guard !isBlocked else { return }
        hasActiveSheet = true
        presentations += 1
    }

    mutating func sheetContentAppeared() { gate.sheetAppeared() }

    // Skip, Log and Cancel clear the item; RootView's onChange then asks the
    // gate for the dismissal's timeout token.
    mutating func clearSheet() {
        hasActiveSheet = false
        if gate.isSheetOnScreen {
            pendingToken = gate.dismissalRequested()
        }
    }
}

@main
enum SheetHandoffGateTests {
    static func main() {
        var model = RootModel()
        var unblockedEdges = 0
        func observe(_ change: (inout RootModel) -> Void) {
            let wasBlocked = model.isBlocked
            change(&model)
            if wasBlocked && !model.isBlocked {
                // The one presenting path: onChange(isAppCapturePresentationBlocked).
                unblockedEdges += 1
                model.candidateCheck()
            }
        }

        observe { $0.candidateCheck() }
        observe { $0.sheetContentAppeared() }
        precondition(model.presentations == 1)

        // Skip: the item is cleared but the sheet is still animating out.
        observe { $0.clearSheet() }
        precondition(model.isBlocked, "a dismissing sheet still blocks the next card")
        // Triggers that used to present mid-dismissal: a store reload changing
        // the review state, notification taps and the old fixed delays.
        for _ in 0..<3 { observe { $0.candidateCheck() } }
        precondition(model.presentations == 1, "no second sheet while the dismissal is in flight")
        precondition(unblockedEdges == 0)

        observe { $0.gate.sheetDidDismiss() }
        precondition(unblockedEdges == 1 && model.presentations == 2,
                     "the next card is requested exactly once, after the dismissal")
        observe { $0.sheetContentAppeared() }
        observe { $0.candidateCheck() }
        precondition(model.presentations == 2)

        // A dismissal that never reports is released by its own timeout only.
        observe { $0.clearSheet() }
        let staleToken = model.pendingToken!
        observe { $0.gate.dismissalTimedOut(staleToken - 1) }
        precondition(model.isBlocked, "an older timeout does not release the gate")
        observe { $0.gate.dismissalTimedOut(staleToken) }
        precondition(!model.gate.isSheetOnScreen && unblockedEdges == 2 && model.presentations == 3,
                     "the timeout releases the gate and the next card is requested once")

        // A timeout that fires after the sheet dismissed and the next card
        // appeared must not release that new card's gate.
        observe { $0.sheetContentAppeared() }
        observe { $0.clearSheet() }
        let token = model.pendingToken!
        observe { $0.gate.sheetDidDismiss() }
        precondition(model.presentations == 4)
        observe { $0.sheetContentAppeared() }
        observe { $0.gate.dismissalTimedOut(token) }
        precondition(model.isBlocked && model.gate.isSheetOnScreen, "a late timeout leaves the new sheet's gate alone")

        // RootView wiring.
        let root = try! String(contentsOfFile: "Views/RootView.swift", encoding: .utf8)
        precondition(root.contains(".sheet(item: $activeSheet, onDismiss: rootSheetDidDismiss)"))
        precondition(root.contains("rootSheetHandoff.sheetAppeared()"))
        precondition(root.contains("|| rootSheetHandoff.isSheetOnScreen"),
                     "automatic cards wait while the root sheet is on screen")
        for name in ["finishPlannedEventReview", "skipPlannedEventReview", "logPlannedEventActual"] {
            let body = root.range(of: "private func \(name)(").map { String(root[$0.upperBound...].prefix(2_400)) } ?? ""
            let end = body.range(of: "\n    }\n").map { String(body[..<$0.lowerBound]) } ?? body
            precondition(!end.isEmpty && !end.contains("schedulePlannedEventReviewIfNeeded"),
                         "\(name) must leave presenting the next card to the dismissal")
        }
        print("ok")
    }
}
