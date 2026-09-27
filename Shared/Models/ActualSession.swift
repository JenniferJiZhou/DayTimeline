import Foundation

struct ActualSession: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var category: LifeCategory
    var startTime: Date
    var endTime: Date
    var note: String?
    var locationName: String?
    var linkedScheduledEventId: UUID?
    var plannedOccurrenceStartTime: Date? = nil
    var plannedOccurrenceEndTime: Date? = nil
    var plannedTitleSnapshot: String? = nil
    var plannedCategoryNameSnapshot: String? = nil
    var plannedLocationSnapshot: String? = nil
    var plannedNoteSnapshot: String? = nil
    var linkedTaskKindRaw: String? = nil
    var linkedTaskId: String? = nil
    var linkedTaskTitleSnapshot: String? = nil
    var linkedTaskCategoryNameSnapshot: String? = nil
    var linkedTaskDateSnapshot: Date? = nil
    var linkedDeadlineOccurrenceDueDate: Date? = nil
    var originRawValue: String? = nil
}
