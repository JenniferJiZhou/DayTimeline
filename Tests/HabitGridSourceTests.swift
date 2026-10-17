import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let gridSource = try String(contentsOf: root.appendingPathComponent("Views/HabitGridView.swift"), encoding: .utf8)
let habitsSource = try String(contentsOf: root.appendingPathComponent("Views/HabitsView.swift"), encoding: .utf8)

func block(_ source: String, from start: String, to end: String) -> String {
    guard let lower = source.range(of: start),
          let upper = source.range(of: end, range: lower.upperBound..<source.endIndex)
    else { preconditionFailure("missing block starting \(start)") }
    return String(source[lower.lowerBound..<upper.lowerBound])
}

// Pinned headers like the Matrix grid, without iOS 18-only scroll APIs.
for literal in [
    "ScrollView([.horizontal, .vertical])",
    ".overlay(alignment: .topLeading) { habitHeaderOverlay }",
    ".overlay(alignment: .topLeading) { dateColumnOverlay(days: days) }",
    ".overlay(alignment: .topLeading) { cornerOverlay }",
    "HabitGridScrollOffsetPreferenceKey",
    "MatrixGridPinnedHeaderOffset.offset(",
    "NSView.boundsDidChangeNotification",
] {
    precondition(gridSource.contains(literal), "grid: \(literal)")
}
for unavailable in ["onScrollGeometryChange", "ScrollPosition(", ".scrollPosition("] {
    precondition(!gridSource.contains(unavailable), "grid must not use \(unavailable)")
}

// One lazily created row per day, identified by the day key, with a fixed height.
let content = block(gridSource, from: "private func scrollContent", to: "private func row(for day")
precondition(content.contains("LazyVStack(alignment: .leading, spacing: 0)"))
precondition(content.contains("ForEach(days, id: \\.key)") && content.contains(".id(day.key)"))
precondition(gridSource.contains("static let rowHeight: CGFloat = 44"))
let row = block(gridSource, from: "private func row(for day", to: "@ViewBuilder\n    private var scrollMarkers")
precondition(row.contains(".frame(height: Self.rowHeight)"))
precondition(row.contains(".background(day == today ? Self.todayTint : Color.clear)"), "today's row is tinted")
precondition(!gridSource.contains(".shadow("))

// Growing the window: near either edge, and an exact shift for days added above.
precondition(gridSource.contains("static let extensionThreshold = 15"))
let report = block(gridSource, from: "private func reportVisibleDays", to: "private func compensateForPrependedDays")
precondition(report.contains("onExtendBackward()") && report.contains("onExtendForward()"))
let compensate = block(gridSource, from: "private func compensateForPrependedDays", to: "static let todayTint")
precondition(compensate.contains("CGFloat(added) * Self.rowHeight"))
precondition(compensate.contains("scrollController.shiftVertically(by: shift)"))
precondition(gridSource.contains(".onChange(of: store.window) { old, new in\n            compensateForPrependedDays("))

// Cells: empty past or current cells check in, dots open the editor, future cells are inert.
let cell = block(gridSource, from: "private struct HabitGridCell", to: "private extension View")
precondition(cell.contains(".disabled(isFuture)"))
let activate = block(cell, from: "private func activate()", to: "\n    }\n}")
precondition(activate.contains("guard !isFuture else { return }"))
precondition(activate.contains("store.checkIn(habitID: habit.id, day: day)"))
precondition(activate.contains("editingCell = key"))
precondition(cell.contains(".habitEntryEditor(isPresented:") && cell.contains("HabitEntryEditor(store: store"))
precondition(cell.contains("HabitCellAccessibility.label(") && cell.contains("HabitCellAccessibility.value("))

// The page refreshes itself; only completed, successful imports count, merged by a short delay.
let receive = block(habitsSource, from: "NSPersistentCloudKitContainer.eventChangedNotification", to: "private func content")
for literal in ["event.type == .import", "event.endDate != nil", "event.succeeded", "scheduleRemoteRefresh()"] {
    precondition(receive.contains(literal), "import handling: \(literal)")
}
precondition(habitsSource.contains("try? await Task.sleep(for: .milliseconds(500))"))
precondition(habitsSource.contains("remoteRefreshTask?.cancel()"))
precondition(habitsSource.contains("if phase == .active { store?.refresh() }"))
precondition(habitsSource.contains("HabitStore(modelContainer: modelContext.container)"))
precondition(habitsSource.contains("@State private var store: HabitStore?"))
precondition(habitsSource.contains("HabitDatePolicy.initialWindow(today: today)"))
precondition(habitsSource.contains("HabitDatePolicy.yearRangeTitle("))
precondition(habitsSource.contains("Button(\"Today\", action: returnToToday)"))

print("HabitGridSourceTests passed")
