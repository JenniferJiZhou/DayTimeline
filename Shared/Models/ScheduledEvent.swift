import Foundation

enum LinkedTimeBlockItemKind: String, Codable, CaseIterable, Identifiable {
    case due
    case project
    case flower
    case growth

    var id: String { rawValue }

    var linkDisplayLabel: String {
        switch self {
        case .due:
            "Due"
        case .project:
            "Project"
        case .flower:
            "Flower"
        case .growth:
            "Growth"
        }
    }
}

struct LinkedTimeBlockItemSelection: Identifiable, Equatable {
    let kind: LinkedTimeBlockItemKind
    let id: String
    let title: String
    let subtitle: String?
    let categoryName: String?
    let date: Date?
    let deadlineOccurrenceDueDate: Date?

    var listIdentity: String {
        if let deadlineOccurrenceDueDate {
            return "\(kind.rawValue)-\(id)-\(deadlineOccurrenceDueDate.timeIntervalSinceReferenceDate)"
        }

        return "\(kind.rawValue)-\(id)"
    }
}

extension LinkedTimeBlockItemSelection {
    init?(
        kindRawValue: String?,
        id: String?,
        titleSnapshot: String?,
        categoryNameSnapshot: String?,
        dateSnapshot: Date?,
        deadlineOccurrenceDueDate: Date?
    ) {
        guard let kindRawValue,
              let kind = LinkedTimeBlockItemKind(rawValue: kindRawValue),
              let id,
              let titleSnapshot,
              !titleSnapshot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }

        self.kind = kind
        self.id = id
        title = titleSnapshot
        subtitle = categoryNameSnapshot.map(CategoryNameFormatting.displayName)
        categoryName = categoryNameSnapshot
        date = dateSnapshot
        self.deadlineOccurrenceDueDate = deadlineOccurrenceDueDate
    }

    func suggestedLifeCategory(in categories: [LifeCategory]) -> LifeCategory? {
        let sortedCategories = categories.sorted { $0.sortOrder < $1.sortOrder }

        for name in suggestedCategoryNames {
            if let category = sortedCategories.first(where: {
                $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
            }) {
                return category
            }
        }

        return nil
    }

    private var suggestedCategoryNames: [String] {
        var names: [String] = []

        if let categoryName {
            names.append(categoryName)
        }

        switch kind {
        case .due:
            break
        case .project:
            names.append("Build / Projects")
        case .flower:
            names.append("Build / Flowers")
        case .growth:
            names.append("Study")
        }

        return names
    }
}

struct ScheduledEvent: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var category: LifeCategory
    var startTime: Date
    var endTime: Date
    var isAllDay: Bool = false
    var note: String?
    var locationName: String?
    var repeatRule: EventRepeatRule = .none
    var repeatEndDate: Date? = nil
    var excludedOccurrenceStartTimes: [Date] = []
    var customRepeatInterval: Int = 1
    var customRepeatUnitRawValue: String = CustomRepeatUnit.week.rawValue
    var customRepeatWeekdayValues: [Int] = []
    var customRepeatMonthDayValues: [Int] = []
    var linkedTaskKindRaw: String? = nil
    var linkedTaskId: String? = nil
    var linkedTaskTitleSnapshot: String? = nil
    var linkedTaskCategoryNameSnapshot: String? = nil
    var linkedTaskDateSnapshot: Date? = nil
    var linkedDeadlineOccurrenceDueDate: Date? = nil
    var archivedAt: Date? = nil
    var archivedOccurrenceStartTimes: [Date]? = nil

    func isArchived(startingAt start: Date) -> Bool {
        if !repeatRule.isRepeating { return archivedAt != nil }
        return (archivedOccurrenceStartTimes ?? []).contains {
            abs($0.timeIntervalSince(start)) < 1
        }
    }
}

extension ScheduledEvent {
    var customRepeatUnit: CustomRepeatUnit {
        CustomRepeatUnit(rawValue: customRepeatUnitRawValue) ?? .week
    }

    var normalizedCustomRepeatInterval: Int {
        max(customRepeatInterval, 1)
    }

    func customWeekdayValues(calendar: Calendar = .current) -> [Int] {
        let values = customRepeatWeekdayValues
            .filter { (1...7).contains($0) }
            .uniqueSorted()

        if !values.isEmpty {
            return values
        }

        return [calendar.component(.weekday, from: startTime)]
    }

    func customMonthDayValues(calendar: Calendar = .current) -> [Int] {
        let values = customRepeatMonthDayValues
            .filter { (1...30).contains($0) }
            .uniqueSorted()

        if !values.isEmpty {
            return values
        }

        return [min(calendar.component(.day, from: startTime), 30)]
    }

    func repeatSummary(calendar: Calendar = .current) -> String {
        switch repeatRule {
        case .none, .daily, .weekly, .biweekly:
            return repeatRule.title

        case .custom:
            let interval = normalizedCustomRepeatInterval

            switch customRepeatUnit {
            case .day:
                return interval == 1
                    ? "Every day"
                    : "Every \(interval) days"

            case .week:
                let weekdayText = customWeekdayValues(calendar: calendar)
                    .sortedByDisplayWeekday()
                    .map(Self.shortWeekdayName)
                    .joined(separator: ", ")

                let prefix = interval == 1
                    ? "Every week"
                    : "Every \(interval) weeks"

                return weekdayText.isEmpty ? prefix : "\(prefix) on \(weekdayText)"

            case .month:
                let dayText = customMonthDayValues(calendar: calendar)
                    .map(String.init)
                    .joined(separator: ", ")

                let prefix = interval == 1
                    ? "Every month"
                    : "Every \(interval) months"

                return dayText.isEmpty ? prefix : "\(prefix) on days \(dayText)"

            case .year:
                return interval == 1
                    ? "Every year"
                    : "Every \(interval) years"
            }
        }
    }

    private static func shortWeekdayName(for value: Int) -> String {
        switch value {
        case 1:
            "Sun"
        case 2:
            "Mon"
        case 3:
            "Tue"
        case 4:
            "Wed"
        case 5:
            "Thu"
        case 6:
            "Fri"
        case 7:
            "Sat"
        default:
            ""
        }
    }
}

private extension Array where Element == Int {
    func uniqueSorted() -> [Int] {
        Array(Set(self)).sorted()
    }

    func sortedByDisplayWeekday() -> [Int] {
        let order = [2, 3, 4, 5, 6, 7, 1]
        return sorted {
            (order.firstIndex(of: $0) ?? Int.max) < (order.firstIndex(of: $1) ?? Int.max)
        }
    }
}
