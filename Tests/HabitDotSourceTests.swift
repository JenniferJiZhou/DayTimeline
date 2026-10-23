import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let dotSource = try String(contentsOf: root.appendingPathComponent("Views/HabitDotView.swift"), encoding: .utf8)
let editorSource = try String(contentsOf: root.appendingPathComponent("Views/HabitEntryEditor.swift"), encoding: .utf8)

func block(_ source: String, from start: String, to end: String) -> String {
    guard let lower = source.range(of: start),
          let upper = source.range(of: end, range: lower.upperBound..<source.endIndex)
    else { preconditionFailure("missing block starting \(start)") }
    return String(source[lower.lowerBound..<upper.lowerBound])
}
func count(_ needle: String, in source: String) -> Int {
    source.components(separatedBy: needle).count - 1
}

// The dot: size from diameter, fixed 44-pt cell, petals only with a note, no glyphs.
let dot = block(dotSource, from: "struct HabitDotView: View", to: "struct HabitNotePetals")
precondition(dot.contains("static let cellSide: CGFloat = 44"))
precondition(dot.contains(".frame(width: size.diameter, height: size.diameter)"))
precondition(dot.contains(".frame(width: Self.cellSide, height: Self.cellSide)"))
precondition(dot.contains("if hasNote {\n                HabitNotePetals("), "petals only when hasNote")
precondition(count("HabitNotePetals(", in: dot) == 1)
for glyph in ["Text(", "Image(", "Label(", ".overlay", ".badge"] {
    precondition(!dot.contains(glyph), "dot must not draw \(glyph)")
}
let petals = block(dotSource, from: "struct HabitNotePetals", to: "enum HabitCellAccessibility")
precondition(petals.contains("static let maximumReach: CGFloat = 3"))
precondition(petals.contains("static let petalCount = 8"))
precondition(petals.contains("Ellipse()") && petals.contains(".opacity(0.42)"))
precondition(!dotSource.contains(".shadow("))

// Accessibility wording.
for phrase in ["\"Not checked in\"", "\"Checked in, \\(size), with note\"", "\"Checked in, \\(size)\"",
               "HabitDatePolicy.fullTitle(day)"] {
    precondition(dotSource.contains(phrase), "accessibility: \(phrase)")
}
precondition(dotSource.contains("#Preview") && editorSource.contains("#Preview"))

// The editor writes only from Save; Remove confirms when a saved note would be lost.
// The preview seeds its own data, so it is left out.
let editorCode = editorSource.components(separatedBy: "#Preview(")[0]
precondition(count("store.saveEntry(", in: editorCode) == 1)
let save = block(editorSource, from: "private func save()", to: "private func requestRemove()")
precondition(save.contains("store.saveEntry(") && save.contains("dismiss()"))
precondition(save.contains("catch {\n            errorMessage = error.localizedDescription"), "failed save keeps the editor open")
let requestRemove = block(editorSource, from: "private func requestRemove()", to: "private func remove()")
precondition(requestRemove.contains("if entry.hasNote {\n            isConfirmingRemove = true"))
precondition(editorSource.contains(".alert(\"Remove this check-in?\", isPresented: $isConfirmingRemove)"))
precondition(count("store.cancelCheckIn(", in: editorCode) == 1)
precondition(block(editorSource, from: "private func remove()", to: "extension HabitDotSize").contains("store.cancelCheckIn("))
precondition(editorSource.contains("Button(\"Cancel\") { dismiss() }"))
precondition(editorSource.contains("@State private var dotSize: HabitDotSize") && editorSource.contains("@State private var note: String"))
precondition(editorSource.contains("Text(HabitDatePolicy.fullTitle(entry.day))"))
precondition(editorSource.contains("TextField(isNoteFocused ? \"\" : \"Note\", text: $note, axis: .vertical)"))

// Sheet on compact width, popover elsewhere.
precondition(editorSource.contains(".presentationDetents([.medium])"))
precondition(editorSource.contains("content.popover(isPresented: $isPresented"))
precondition(editorSource.contains("horizontalSizeClass == .compact"))

print("HabitDotSourceTests passed")
