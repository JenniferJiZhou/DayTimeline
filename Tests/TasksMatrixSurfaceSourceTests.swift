import Foundation

let sourceURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("Views/TasksView.swift")
let source = try String(contentsOf: sourceURL, encoding: .utf8)
let matrixViewURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("Views/MatrixView.swift")
let matrixViewSource = try String(contentsOf: matrixViewURL, encoding: .utf8)
let matrixStoreURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("Shared/Stores/MatrixStore.swift")
let matrixStoreSource = try String(contentsOf: matrixStoreURL, encoding: .utf8)

for requiredLiteral in [
    "DO",
    "Matrix",
    "dayTimeline.tasks.surfaceMode",
    "DueBoardView",
    "PersonalTaskSectionView",
    "TinyTaskStripView",
] {
    precondition(
        source.contains(requiredLiteral),
        "TasksView.swift must retain \(requiredLiteral)"
    )
}

for forbiddenViewLiteral in [
    "hasPerformedInitialRefresh",
    "@State private var isRefreshing",
    // refresh() runs synchronously, so a "refreshing" flag can never be observed.
    "isRefreshing",
    "Syncing Matrix",
    ".onAppear",
] {
    precondition(
        !matrixViewSource.contains(forbiddenViewLiteral),
        "MatrixView.swift must not own \(forbiddenViewLiteral)"
    )
}

precondition(
    matrixViewSource.contains(".task(id: projectionRevisionKey)"),
    "MatrixView may own only revision-keyed projection work, not refresh lifecycle work"
)

precondition(
    matrixViewSource.contains(
        "Button(\"Retry\") {\n                        matrixStore.refresh()\n                    }"
    ),
    "MatrixView may refresh only from the explicit Retry button"
)

for requiredViewLiteral in [
    "matrixStore.hasLoaded",
    "matrixStore.lastRefreshError",
    "if matrixStore.matrix != nil {",
] {
    precondition(
        matrixViewSource.contains(requiredViewLiteral),
        "MatrixView.swift must use \(requiredViewLiteral)"
    )
}

for requiredStoreLiteral in [
    "private(set) var hasLoaded",
    "private(set) var lastRefreshError",
    "lastRefreshError = error.localizedDescription",
] {
    precondition(
        matrixStoreSource.contains(requiredStoreLiteral),
        "MatrixStore.swift must publish \(requiredStoreLiteral)"
    )
}

// refresh() is synchronous, so a published "refreshing" flag flips true and back
// before any view can read it; it only forced a redraw on every no-op refresh.
for forbiddenStoreLiteral in ["isRefreshing", "itemsByCell"] {
    precondition(
        !matrixStoreSource.contains(forbiddenStoreLiteral),
        "MatrixStore.swift must not publish dead state \(forbiddenStoreLiteral)"
    )
}

precondition(
    !matrixStoreSource.contains(
        "catch {\n            modelContext.rollback()\n            reloadSnapshots()\n        }\n    }\n\n    func createMatrix"
    ),
    "MatrixStore.refresh catch must preserve cached snapshots"
)

print("Tasks matrix surface source test passed")
