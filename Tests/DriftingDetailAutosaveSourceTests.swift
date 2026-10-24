import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = try String(contentsOf: root.appendingPathComponent("Views/OffTaskEditor.swift"), encoding: .utf8)
let detailSource = try String(contentsOf: root.appendingPathComponent("Views/TimelineItemDetailView.swift"), encoding: .utf8)

guard let start = source.range(of: "struct ActualOffTaskDetailEditor: View") else {
    preconditionFailure("missing ActualOffTaskDetailEditor")
}
let detailEditor = String(source[start.lowerBound...])
let offTaskEditor = String(source[..<start.lowerBound])

// The Actual detail card saves Drifting as it changes, with no inline Save row or undo notice.
precondition(!detailEditor.contains("Button(\"Save\")"), "detail editor must not show Save")
precondition(!detailEditor.contains("Button(\"Cancel\")"), "detail editor must not show Cancel")
precondition(!detailEditor.contains("publishUndo"), "no undo notice covering the slider")
precondition(detailEditor.contains("try store.setActualOffTask(id: session.id, configuration: configuration)"), "auto-saves")
precondition(detailEditor.contains("onSliderEditingChanged:"), "commits when the slider is released")
precondition(detailEditor.contains("if !isSliding { commit() }"), "no saves mid-drag")
precondition(detailSource.contains("ActualOffTaskDetailEditor(store: store, session: session)"))

// The shared editor exposes slider editing, defaulted so Edit and Log Actual are unchanged.
precondition(offTaskEditor.contains("var onSliderEditingChanged: ((Bool) -> Void)? = nil"))
precondition(offTaskEditor.contains("onEditingChanged: { onSliderEditingChanged?($0) }"))

print("DriftingDetailAutosaveSourceTests passed")
