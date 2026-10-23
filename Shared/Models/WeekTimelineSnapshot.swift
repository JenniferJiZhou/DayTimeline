import Foundation

enum WeekTimelineItemKind: Equatable {
    case scheduled
    case actual

    var title: String {
        switch self {
        case .scheduled:
            "Scheduled"
        case .actual:
            "Actual"
        }
    }
}

struct WeekTimelineItem: Identifiable {
    var id: String
    var kind: WeekTimelineItemKind
    var title: String
    var category: LifeCategory
    var startTime: Date
    var endTime: Date
    var locationName: String?
    var linkedKind: LinkedTimeBlockItemKind?
    var linkedTaskId: String?
    var linkedTaskTitleSnapshot: String?
    var linkedTaskCategoryNameSnapshot: String?
    var linkedDisplayMetadata: LinkedTaskDisplayMetadata?
    var selection: SelectedTimelineItem
    var offTask: ActualOffTask? = nil
}

struct WeekTimelineDay: Identifiable {
    var date: Date
    var allDayEvents: [ScheduledEventOccurrence]
    var items: [WeekTimelineItem]
    var deadlines: [DeadlineItem]
    var highImportanceMemos: [PersistedTinyTaskItem]
    var tinyTasks: [PersistedTinyTaskItem]

    var id: Date { date }
}

struct WeekTimelineBufferWeek: Identifiable {
    var start: Date
    var days: [WeekTimelineDay]

    var id: Date { start }
}
