import Foundation

let projectRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let gridURL = projectRoot.appendingPathComponent("Views/MatrixGridView.swift")
let matrixViewURL = projectRoot.appendingPathComponent("Views/MatrixView.swift")
let rootViewURL = projectRoot.appendingPathComponent("Views/RootView.swift")
let appURL = projectRoot.appendingPathComponent("DayTimelineApp.swift")
let matrixStoreURL = projectRoot.appendingPathComponent("Shared/Stores/MatrixStore.swift")

guard FileManager.default.fileExists(atPath: gridURL.path) else {
    preconditionFailure("MatrixGridView.swift must exist")
}

let gridSource = try String(contentsOf: gridURL, encoding: .utf8)
let matrixViewSource = try String(contentsOf: matrixViewURL, encoding: .utf8)
let rootViewSource = try String(contentsOf: rootViewURL, encoding: .utf8)
let appSource = try String(contentsOf: appURL, encoding: .utf8)
let matrixStoreSource = try String(contentsOf: matrixStoreURL, encoding: .utf8)

for requiredLiteral in [
    "struct MatrixGridView: View",
    "struct MatrixCellDescriptor",
    "enum MatrixDeadlineProjection",
    "ScrollView([.horizontal, .vertical])",
    "ScrollViewReader",
    "GeometryReader { viewport in",
    ".frame(minWidth: gridWidth, maxWidth: gridWidth, minHeight: minHeight, alignment: .topLeading)",
    ".defaultScrollAnchor(.topLeading)",
    "LazyVStack",
    "LazyHStack",
    ".coordinateSpace(name:",
    "MatrixGridScrollOffsetPreferenceKey",
    "topHeaderOverlay",
    "leftHeaderOverlay",
    "MatrixCellProjectionCache",
    "MatrixGridCellProjectionState",
    "MatrixGridRowProjectionState",
    "+\\(hiddenCount) more",
    "Show less",
    "Current Period",
    "isCurrentPeriod",
    "Button(\"Add\", action: onAddItem)",
    ".accessibilityLabel(\"Add item\")",
    ".matrixGridBoundaries()",
] {
    precondition(gridSource.contains(requiredLiteral), "MatrixGridView.swift must contain \(requiredLiteral)")
}

precondition(
    gridSource.contains(
        ".frame(width: columnWidth, height: columnHeaderHeight, alignment: .center)"
    ),
    "Matrix period titles must be centered inside their columns"
)
precondition(
    gridSource.contains(
        ".frame(width: rowHeaderWidth, height: columnHeaderHeight, alignment: .center)"
    ) && gridSource.contains(".multilineTextAlignment(.center)"),
    "Matrix corner and row names must be centered inside their boxes"
)
precondition(
    !gridSource.contains(".overlay(alignment: .bottom) { Divider() }")
        && !gridSource.contains(".overlay(alignment: .trailing) { Divider() }"),
    "Matrix boundaries must use explicit horizontal and vertical strokes instead of ambiguous Dividers"
)
precondition(
    gridSource.components(separatedBy: ".matrixGridBoundaries()").count == 5,
    "period headers, the corner, row headers, and body cells must share one boundary renderer"
)

precondition(
    gridSource.components(separatedBy: "ScrollView([.horizontal, .vertical])").count == 2,
    "MatrixGridView must own exactly one two-axis ScrollView"
)
precondition(
    !gridSource.contains("ScrollView(.vertical)"),
    "MatrixGridView must not create a vertical ScrollView per Period"
)
precondition(
    matrixViewSource.contains("MatrixGridView("),
    "MatrixView must replace the Task 5 placeholder with MatrixGridView"
)
precondition(
    matrixViewSource.contains("Text(matrix.name)"),
    "The configured Matrix name must remain visible above the grid"
)
precondition(
    matrixViewSource.contains("try matrixStore.applyConfigurationChange(draft, now: refreshNow)\n                        matrixStore.refresh(now: refreshNow)"),
    "Saving Matrix repair must immediately refresh rollover maintenance"
)
for requiredProjectionLiteral in [
    "@StateObject private var gridProjectionModel",
    "MatrixGridProjectionModel",
    "configurationRevision",
    "itemRevision",
    "deadlineRevision",
    "changedItemIDs",
] {
    precondition(
        matrixViewSource.contains(requiredProjectionLiteral),
        "Matrix projection wiring must contain \(requiredProjectionLiteral)"
    )
}
precondition(
    !gridSource.contains("let projection = MatrixDeadlineProjection.make("),
    "MatrixGridView init must not rebuild the complete projection"
)

// Offset ownership is platform-exclusive: macOS observes its one NSScrollView,
// while iOS consumes only the named-coordinate SwiftUI preference.
for requiredOffsetLifecycleLiteral in [
    "MatrixGridIOSPreferenceOffsetModifier",
    "MatrixGridMacScrollObserver",
    "static func dismantleNSView",
    "if scrollView === found {",
    "contentOriginMarker = view",
    "func detach()",
    "NotificationCenter.default.removeObserver(observer)",
] {
    precondition(
        gridSource.contains(requiredOffsetLifecycleLiteral),
        "Matrix grid offset ownership must contain \(requiredOffsetLifecycleLiteral)"
    )
}

precondition(
    gridSource.components(separatedBy: ".onPreferenceChange(MatrixGridScrollOffsetPreferenceKey.self)").count == 2,
    "iOS must have exactly one SwiftUI preference-to-offset writer"
)
precondition(
    gridSource.components(separatedBy: "scrollOffset = $0").count == 2,
    "only the iOS preference modifier may assign scrollOffset directly"
)
precondition(
    gridSource.components(separatedBy: "MatrixGridMacScrollObserver(offset: $scrollOffset)").count == 2,
    "macOS must install exactly one native offset observer"
)
precondition(
    gridSource.components(separatedBy: "offset.wrappedValue = MatrixGridPinnedHeaderOffset.offset(").count == 2,
    "the macOS observer must have exactly one offset writer"
)
for forbiddenIOSObserverLiteral in [
    "UIViewRepresentable",
    "UIScrollView",
    "observe(\\.contentOffset",
    "MatrixGridNativeScrollObserver",
] {
    precondition(
        !gridSource.contains(forbiddenIOSObserverLiteral),
        "iOS must not use an async/KVO native scroll writer: \(forbiddenIOSObserverLiteral)"
    )
}

let attachStart = gridSource.range(of: "func attach(to view: NSView)")!
let publishStart = gridSource.range(
    of: "private func publish()",
    range: attachStart.upperBound..<gridSource.endIndex
)!
let attachSource = String(gridSource[attachStart.lowerBound..<publishStart.lowerBound])
let detachPosition = attachSource.range(of: "detach()")!
let newOwnerPosition = attachSource.range(of: "scrollView = found")!
precondition(
    detachPosition.lowerBound < newOwnerPosition.lowerBound,
    "macOS must detach the old notification token before retaining a new scroll view"
)

// Matrix refresh shares the existing app lifecycle boundaries. CloudKit events
// refresh only after a completed, successful import, and both stores share the
// app's existing main context.
precondition(
    rootViewSource.components(separatedBy: "matrixStore.refresh()").count == 6,
    "RootView must refresh Matrix on appearance, command completion, active scene, successful Cloud import, and time-zone change"
)
// Diagnostic timing statements do not change which lifecycle boundary refreshes
// the stores. Keep this assertion about those calls rather than adjacent logs.
let refreshIntegrationSource = rootViewSource.split(separator: "\n", omittingEmptySubsequences: false)
    .filter { !$0.contains("StartupPerformance.") }
    .joined(separator: "\n")
for requiredRefreshLiteral in [
    ".onAppear {\n            store.refreshFromPersistentStoreIfStale()\n            matrixStore.refresh()",
    "if phase == .active {\n                store.refreshFromPersistentStoreIfStale()\n                matrixStore.refresh()",
    "event.type == .import",
    "event.endDate != nil",
    "event.succeeded",
] {
    precondition(
        refreshIntegrationSource.contains(requiredRefreshLiteral),
        "RootView refresh integration must contain \(requiredRefreshLiteral)"
    )
}
for requiredBoundaryLifecycleLiteral in [
    "@State private var matrixBoundaryRefreshTask",
    "MatrixBoundaryRefreshPolicy.delayUntilNextBoundary",
    "scheduleMatrixBoundaryRefresh()",
    "cancelMatrixBoundaryRefresh()",
    ".onChange(of: matrixStore.periods)",
    "NSSystemTimeZoneDidChange",
    "store.invalidateDeadlineProjection()",
] {
    precondition(
        rootViewSource.contains(requiredBoundaryLifecycleLiteral),
        "RootView Matrix boundary lifecycle must contain \(requiredBoundaryLifecycleLiteral)"
    )
}
precondition(
    appSource.contains("MatrixStore(modelContext: container.mainContext)"),
    "DayTimelineApp must construct MatrixStore from the existing main context"
)
precondition(
    appSource.contains("appendingPathComponent(\"DayTimeline/StoreSplitSelfTest\", isDirectory: true)"),
    "The isolated self-test must publish its marker at the stable Application Support path"
)
for requiredRefreshStoreLiteral in [
    "private(set) var lastRefreshError",
    "deduplicateTransitions(activeTransitions)",
    "for duplicate in deduplicated.duplicates",
] {
    precondition(
        matrixStoreSource.contains(requiredRefreshStoreLiteral),
        "MatrixStore refresh contract must contain \(requiredRefreshStoreLiteral)"
    )
}

print("Matrix grid source test passed")
