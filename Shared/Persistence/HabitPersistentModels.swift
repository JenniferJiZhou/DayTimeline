import Foundation
import SwiftData

// Synced through CloudKit: no unique attributes and no relationships. Once a
// field has synced it can never be renamed or retyped.

@Model
final class PersistedHabit {
    var id: UUID = UUID()
    var title: String = ""
    var colorHex: String = ""
    var sortOrder: Double = 0
    var isArchived: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        title: String = "",
        colorHex: String = "",
        sortOrder: Double = 0,
        isArchived: Bool = false,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class PersistedHabitEntry {
    var id: UUID = UUID()
    var habitID: UUID = UUID()
    var dayKey: String = ""
    var isCompleted: Bool = true
    // Separate from cancellation: older false isCompleted values stay blank.
    var isIncomplete: Bool = false
    var dotSizeRawValue: String = "medium"
    var note: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        habitID: UUID = UUID(),
        dayKey: String = "",
        isCompleted: Bool = true,
        isIncomplete: Bool = false,
        dotSizeRawValue: String = "medium",
        note: String = "",
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.habitID = habitID
        self.dayKey = dayKey
        self.isCompleted = isCompleted
        self.isIncomplete = isIncomplete
        self.dotSizeRawValue = dotSizeRawValue
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
