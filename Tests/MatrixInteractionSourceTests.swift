import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

func source(_ relativePath: String) throws -> String {
    let url = root.appendingPathComponent(relativePath)
    guard FileManager.default.fileExists(atPath: url.path) else {
        preconditionFailure("\(relativePath) must exist")
    }
    return try String(contentsOf: url, encoding: .utf8)
}

let grid = try source("Views/MatrixGridView.swift")
let matrix = try source("Views/MatrixView.swift")
let detail = try source("Views/MatrixItemDetailView.swift")
let placement = try source("Views/MatrixNeedsPlacementView.swift")
let project = try source("DayTimeline.xcodeproj/project.pbxproj")
let matrixSources = [grid, matrix, detail, placement].joined(separator: "\n")

for required in [
    "struct PendingMatrixCompletion",
    "pendingCompletions: [MatrixCellDescriptor.ID: PendingMatrixCompletion]",
    "pendingCompletionTasks: [MatrixCellDescriptor.ID: Task<Void, Never>]",
    "if let pending = pendingCompletions[descriptor.id]",
    "reverseCompletion(pending)",
    "cancelPendingCompletion(id: pending.card.id)",
    "pendingCompletionTasks.removeValue(forKey: id)?.cancel()",
    "scheduleRemoval(id: id, token: token, delay: MatrixPresentationPolicy.completedHideDelay)",
    "pendingCompletions[id]?.token == token",
    ".onDisappear(perform: cancelAllPendingCompletionTimers)",
    "pendingCompletionTasks.removeAll()",
    "pendingCompletions.removeAll()",
    ".strikethrough(isPendingCompletion)",
    "restoringPriorStatus: item.status",
    "calendarStore.toggleDeadlineCompletion(occurrence.displayDeadline)",
    "Move to Next Period",
    "Choose Period…",
    "Skip",
    "Delete…",
    "Needs Placement",
] {
    precondition(matrixSources.contains(required), "Matrix interactions must contain \(required)")
}

precondition(
    grid.contains("if !isPendingCompletion, case let .matrixItem(item) = descriptor.source"),
    "DDL and pending cards must not receive Matrix Item terminal or migration actions"
)
precondition(
    grid.contains("MatrixGridInteractionPolicy.laterPeriods("),
    "Choose Period must filter future Periods by chronology, not display order"
)

let capturedRange = matrix.range(of: "pendingCompletions[id] = PendingMatrixCompletion")
let persistedRange = matrix.range(of: "matrixStore.setItemCompleted(id: item.id, isCompleted: true")
let scheduledRange = matrix.range(of: "scheduleRemoval(id: id, token: token, delay: MatrixPresentationPolicy.completedHideDelay)")
precondition(
    capturedRange?.lowerBound ?? matrix.endIndex < persistedRange?.lowerBound ?? matrix.startIndex,
    "Completion must capture the card before persisting it"
)
precondition(
    persistedRange?.lowerBound ?? matrix.endIndex < scheduledRange?.lowerBound ?? matrix.startIndex,
    "Completion must persist before starting the presentation-delay timer"
)

let reopenedRange = matrix.range(of: "restoringPriorStatus: item.status")
let cancelledRange = matrix.range(of: "cancelPendingCompletion(id: pending.card.id)")
precondition(
    reopenedRange?.lowerBound ?? matrix.endIndex < cancelledRange?.lowerBound ?? matrix.startIndex,
    "The second checkbox must persist reopen before cancelling its own pending token"
)

for mutation in [
    "matrixStore.createItem(",
    "matrixStore.updateItem(",
    "matrixStore.migrateItem(",
    "matrixStore.skipItem(",
    "matrixStore.setItemCompleted(",
    "matrixStore.placeItem(",
    "matrixStore.deleteItem(",
] {
    precondition(matrixSources.contains(mutation), "Matrix UI must use \(mutation)")
}

for detailRequirement in [
    "TextField(\"Title\"",
    "TextEditor(text: $note)",
    "LabeledContent(\"Row\"",
    "LabeledContent(\"Category\"",
    "LabeledContent(\"Period\"",
    ".disabled(trimmedTitle.isEmpty)",
] {
    precondition(detail.contains(detailRequirement), "Item detail must contain \(detailRequirement)")
}

precondition(
    placement.contains("compatibleRows") && placement.contains("matrixStore.placeItem("),
    "Needs Placement must repair Matrix Items through valid row/category and Period choices"
)
precondition(
    placement.contains("This DDL needs a matching category row")
        && placement.contains("This DDL is outside every current Period"),
    "Unresolved DDLs must explain whether their row or Period is missing"
)
precondition(
    !placement.contains("placeDeadline") && !placement.contains("migrateDeadline"),
    "Needs Placement must not arbitrarily place DDL occurrences"
)
precondition(
    !matrixSources.localizedCaseInsensitiveContains("undo banner"),
    "Matrix completion must not add an Undo banner"
)

precondition(
    grid.components(separatedBy: "ScrollView([.horizontal, .vertical])").count == 2,
    "Task 8 must preserve exactly one two-axis Matrix scroll owner"
)
precondition(!grid.contains("ScrollView(.vertical)"), "Task 8 must not add a vertical scroll owner")

for filename in ["MatrixItemDetailView.swift", "MatrixNeedsPlacementView.swift"] {
    precondition(
        project.components(separatedBy: "/* \(filename) */").count == 4,
        "\(filename) must have one file reference and one group entry"
    )
    precondition(
        project.components(separatedBy: "/* \(filename) in Sources */").count == 3,
        "\(filename) must be registered exactly once in the Sources phase"
    )
}

print("Matrix interaction source test passed")
