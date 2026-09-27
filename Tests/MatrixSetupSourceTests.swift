import Foundation

let projectRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let setupURL = projectRoot.appendingPathComponent("Views/MatrixSetupView.swift")
let lifeCategoryPickerURL = projectRoot.appendingPathComponent("Views/LifeCategoryPickerControl.swift")
let matrixViewURL = projectRoot.appendingPathComponent("Views/MatrixView.swift")
let tasksViewURL = projectRoot.appendingPathComponent("Views/TasksView.swift")
let persistenceURL = projectRoot.appendingPathComponent("Shared/Persistence/MatrixPersistentModels.swift")
let storeURL = projectRoot.appendingPathComponent("Shared/Stores/MatrixStore.swift")
let appURL = projectRoot.appendingPathComponent("DayTimelineApp.swift")

guard FileManager.default.fileExists(atPath: setupURL.path) else {
    preconditionFailure("MatrixSetupView.swift must exist")
}

let setupSource = try String(contentsOf: setupURL, encoding: .utf8)
let lifeCategoryPickerSource = try String(contentsOf: lifeCategoryPickerURL, encoding: .utf8)
let matrixViewSource = try String(contentsOf: matrixViewURL, encoding: .utf8)
let tasksViewSource = try String(contentsOf: tasksViewURL, encoding: .utf8)
let persistenceSource = try String(contentsOf: persistenceURL, encoding: .utf8)
let storeSource = try String(contentsOf: storeURL, encoding: .utf8)
let appSource = try String(contentsOf: appURL, encoding: .utf8)

for requiredLiteral in [
    "struct MatrixSetupView: View",
    "NavigationStack",
    "Matrix Name",
    "Start Date",
    "End Date",
    "date(byAdding: .day, value: 1",
    "Weekly",
    "Every N Days",
    "Custom",
    "MatrixPeriodPolicy.generate",
    "MatrixPeriodPolicy.validate",
    "Rows",
    "Life Category",
    "Add Category Row",
    "Add Period",
    ".onDelete",
    ".onMove",
    "Preview",
    "Save",
    "Cancel",
    "onPreview",
    "onSave",
    "onCancel",
    "onDelete",
    "This change moves",
    "items needing placement. DDL dates will not be changed.",
    "Delete Matrix",
    "DDL and Life Categories will remain.",
    "parentID",
    "displayName",
    "Move Row Up",
    "Move Period Up",
    ".buttonStyle(.borderless)",
    "clearPreviewImpact",
    "synchronizeGeneratedPeriods()",
    "MatrixPeriodPolicy.stabilizedGeneratedPeriods",
    "generatedPeriodTitleBinding(for:",
    "Section(\"Time Periods\")",
    "Section(\"Category Rows\")",
    "Each row becomes one horizontal category in the Matrix.",
    "LifeCategoryPickerControl(",
    "selectedCategory: lifeCategoryBinding(for: $row)",
    "selectableCategoryIDs:",
    "Button(role: .destructive)",
    "beginRowNameEditing(id:",
    "accessibilityLabel(\"Delete Row\")",
    "VStack(spacing: 0)",
    "GeometryReader { geometry in",
    "List {",
    ".listStyle(.inset)",
    ".frame(width: geometry.size.width, height: geometry.size.height)",
    "bottomActionBar",
    ".frame(height: MatrixSetupLayoutPolicy.actionBarHeight)",
    ".frame(height: MatrixSetupLayoutPolicy.formHeight(availableHeight: geometry.size.height))",
    ".padding(.horizontal, MatrixSetupLayoutPolicy.horizontalPadding)",
    "Button(\"Preview\", action: preview)",
] {
    precondition(
        setupSource.contains(requiredLiteral),
        "MatrixSetupView.swift must contain \(requiredLiteral)"
    )
}

for requiredSheetLiteral in [
    "width: MatrixSetupLayoutPolicy.sheetWidth",
    "height: MatrixSetupLayoutPolicy.sheetHeight",
] {
    precondition(
        matrixViewSource.contains(requiredSheetLiteral),
        "MatrixView edit sheet must contain \(requiredSheetLiteral)"
    )
    precondition(
        !setupSource.contains(requiredSheetLiteral),
        "Inline first-run setup must not be forced to the edit sheet size through \(requiredSheetLiteral)"
    )
}

precondition(
    !setupSource.contains("ScrollView(.horizontal)"),
    "Matrix setup must not nest its vertical list in a horizontal ScrollView"
)
precondition(
    !setupSource.contains("Form {"),
    "Matrix setup must use a natively vertical-scrolling List instead of a clipped macOS Form"
)
precondition(
    !setupSource.contains(".toolbar {"),
    "Matrix setup must render one action bar instead of duplicating actions in a toolbar"
)
precondition(
    !setupSource.contains(".safeAreaInset(edge: .bottom)"),
    "Matrix setup actions must remain outside the scrolling Form"
)
precondition(
    !setupSource.contains(".padding(.bottom, MatrixSetupLayoutPolicy.actionBarHeight)"),
    "Matrix setup must reserve explicit Form height instead of padding an overflowing Form"
)
precondition(
    setupSource.components(separatedBy: "Button(\"Cancel\", action: onCancel)").count == 2,
    "Matrix setup must render exactly one direct Cancel action"
)
precondition(
    setupSource.components(separatedBy: "Button(\"Save\", action: save)").count == 2,
    "Matrix setup must render exactly one direct Save action"
)

precondition(
    !setupSource.contains("disabledCategoryIDs.subtracting"),
    "Matrix rows must allow the same Life Category to be selected more than once"
)
precondition(
    !setupSource.contains("disabled(nextUnboundCategory == nil)"),
    "Adding a row must not stop merely because every category is already represented"
)
precondition(
    !setupSource.contains("!category.isGroup"),
    "Group categories must remain available as Matrix row categories"
)
precondition(
    !setupSource.contains("lifeCategoryBinding(for rowID: UUID)"),
    "Category selection must write through the current row binding instead of looking up a possibly reused row ID"
)

for requiredPickerLiteral in [
    "var disabledCategoryIDs: Set<UUID>",
    "var selectableCategoryIDs: Set<UUID>?",
    "isCategorySelectable",
] {
    precondition(
        lifeCategoryPickerSource.contains(requiredPickerLiteral),
        "LifeCategoryPickerControl.swift must support Matrix-safe selection through \(requiredPickerLiteral)"
    )
}

for requiredMatrixViewLiteral in [
    "matrixStore.createMatrix",
    "matrixStore.previewConfigurationChange",
    "matrixStore.applyConfigurationChange",
    "matrixStore.deleteMatrix",
    "focusedRowID",
    "focusedPeriodID",
    "onTapGesture(count: 2)",
    "Matrix could not be loaded",
    "Retry",
    "matrixStore.refresh()",
    "onFirstRunCancel",
] {
    precondition(
        matrixViewSource.contains(requiredMatrixViewLiteral),
        "MatrixView.swift must contain \(requiredMatrixViewLiteral)"
    )
}

precondition(
    !matrixViewSource.contains("private struct MatrixSetupView"),
    "MatrixView.swift must remove the Task 5 file-private setup bridge"
)

precondition(
    tasksViewSource.contains("onFirstRunCancel: { surfaceMode = .doList }"),
    "TasksView must return to DO when first-run Matrix setup is cancelled"
)

for requiredPersistenceLiteral in [
    "periodGenerationModeRawValue",
    "periodFixedDayCount",
    "var periodGenerationMode: MatrixPeriodGenerationMode",
] {
    precondition(
        persistenceSource.contains(requiredPersistenceLiteral),
        "PersistedMatrix must contain \(requiredPersistenceLiteral)"
    )
}

for requiredStoreLiteral in [
    "periodGenerationMode: draft.periodGenerationMode",
    "persistedMatrix.periodGenerationMode = draft.periodGenerationMode",
    "periodGenerationMode: persistedMatrix.periodGenerationMode",
] {
    precondition(
        storeSource.contains(requiredStoreLiteral),
        "MatrixStore must contain \(requiredStoreLiteral)"
    )
}

for requiredRecoveryLiteral in [
    "recoveredMatrix.periodGenerationModeRawValue = value.periodGenerationModeRawValue",
    "recoveredMatrix.periodFixedDayCount = value.periodFixedDayCount",
] {
    precondition(
        appSource.contains(requiredRecoveryLiteral),
        "Detached recovery must preserve \(requiredRecoveryLiteral)"
    )
}

print("Matrix setup source test passed")
