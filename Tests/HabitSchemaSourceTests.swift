import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let schemaSource = try String(contentsOf: root.appendingPathComponent("Shared/Persistence/DayTimelineSchema.swift"), encoding: .utf8)
let appSource = try String(contentsOf: root.appendingPathComponent("DayTimelineApp.swift"), encoding: .utf8)
let storeSource = try String(contentsOf: root.appendingPathComponent("Shared/Stores/CalendarStore.swift"), encoding: .utf8)

func block(_ source: String, from start: String, to end: String) -> String {
    guard let lower = source.range(of: start),
          let upper = source.range(of: end, range: lower.upperBound..<source.endIndex)
    else { preconditionFailure("missing block starting \(start)") }
    return String(source[lower.lowerBound..<upper.lowerBound])
}

let habitModels = ["PersistedHabit.self", "PersistedHabitEntry.self"]

let versionedModels = block(schemaSource, from: "static var models", to: "enum DayTimelineMigrationPlan")
let synchronized = block(appSource, from: "private static var synchronizedSchema: Schema", to: "private static var localSchema")
let local = block(appSource, from: "private static var localSchema: Schema", to: "private static var legacySchema")
let legacy = block(appSource, from: "private static var legacySchema: Schema", to: "private static var combinedSchema")
let erase = block(storeSource, from: "func eraseAllData()", to: "seedDefaultCategoriesIfNeeded()")

for model in habitModels {
    precondition(versionedModels.contains(model), "versioned schema lists \(model)")
    precondition(synchronized.contains(model), "synchronizedSchema lists \(model)")
    precondition(!local.contains(model), "localSchema must not list \(model)")
    precondition(!legacy.contains(model), "legacySchema must not list \(model)")
}
for model in ["PersistedHabit.self", "PersistedHabitEntry.self"] {
    precondition(erase.contains("try deleteAll(\(model))"), "eraseAllData deletes \(model)")
}

// Habits went into V1 without a migration stage; see the rehearsal notes.
precondition(!schemaSource.contains("DayTimelineSchemaV2"), "no V2 schema")
let stages = block(schemaSource, from: "static var stages: [MigrationStage]", to: "\n    }\n}")
precondition(!stages.contains(".lightweight") && !stages.contains(".custom"), "migration plan has no stages")
precondition(appSource.contains("Schema(versionedSchema: DayTimelineSchemaV1.self)"))

print("HabitSchemaSourceTests passed")
