import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let tasksSource = try String(contentsOf: root.appendingPathComponent("Views/TasksView.swift"), encoding: .utf8)
let habitsSource = try String(contentsOf: root.appendingPathComponent("Views/HabitsView.swift"), encoding: .utf8)
let editorSource = try String(contentsOf: root.appendingPathComponent("Views/HabitEditor.swift"), encoding: .utf8)

func block(_ source: String, from start: String, to end: String) -> String {
    guard let lower = source.range(of: start),
          let upper = source.range(of: end, range: lower.upperBound..<source.endIndex)
    else { preconditionFailure("missing block starting \(start)") }
    return String(source[lower.lowerBound..<upper.lowerBound])
}

// Tasks has three surfaces; stored DO and Matrix choices keep working under the same key.
let modes = block(tasksSource, from: "enum TasksSurfaceMode: String {", to: "}")
precondition(modes.contains("case doList") && modes.contains("case matrix") && modes.contains("case habits"))
precondition(tasksSource.contains("@AppStorage(\"dayTimeline.tasks.surfaceMode\")"))
precondition(tasksSource.contains("TasksSurfaceMode(rawValue: surfaceModeRawValue) ?? .doList"))
for tag in ["Text(\"DO\").tag(TasksSurfaceMode.doList)",
            "Text(\"Matrix\").tag(TasksSurfaceMode.matrix)",
            "Text(\"Tracker\").tag(TasksSurfaceMode.habits)"] {
    precondition(tasksSource.contains(tag), tag)
}
precondition(tasksSource.contains("case .habits:\n                HabitsView(timeContext: store.timeContext)"))
precondition(tasksSource.contains("case .doList:") && tasksSource.contains("case .matrix:"))

// Habits page: New Habit and Manage, and an empty state without sample habits.
precondition(habitsSource.contains("Label(\"New Habit\", systemImage: \"plus\")"))
precondition(habitsSource.contains("Button(\"Manage\") { isShowingManager = true }"))
precondition(habitsSource.contains("HabitEditor(store: store)"))
let empty = block(habitsSource, from: "private func emptyState", to: "private func table")
precondition(empty.contains("Track daily habits"))
precondition(!empty.contains("createHabit"), "no sample habits")

// Manage: add, edit, reorder by dragging, archive, restore; never delete.
for literal in [".onMove(perform: move)", "store.moveHabit(fromOffsets:", "store.archiveHabit(id:",
                "store.restoreHabit(id:", "Section(\"Archived\")", "store.createHabit(title:",
                "store.updateHabit(id:", "HabitPalette.swatches"] {
    precondition(editorSource.contains(literal), "manage: \(literal)")
}
for forbidden in ["onDelete", "role: .destructive", "deleteHabit", "modelContext.delete"] {
    precondition(!editorSource.contains(forbidden), "manage must not \(forbidden)")
}

print("HabitsSurfaceSourceTests passed")
