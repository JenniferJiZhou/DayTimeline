import Foundation

struct DeadlineItem: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var dueDate: Date
    var category: DeadlineCategory
    var note: String
    var isCompleted: Bool
    var createdAt: Date
    var repeatRule: DeadlineRepeatRule = .none
    var completedOccurrenceDueDateValues: [Double] = []
    var excludedOccurrenceDueDateValues: [Double] = []
    var repeatEndDate: Date? = nil
    var customRepeatInterval: Int = 1
    var customRepeatUnitRawValue: String = CustomRepeatUnit.week.rawValue
    var customRepeatWeekdayValues: [Int] = []
    var customRepeatMonthDayValues: [Int] = []
    var remindAt: Date? = nil
    var reminderNotificationIdentifier: String? = nil
    var reminderScopeRaw: String? = nil
    var reminderOccurrenceDate: Date? = nil
}

extension DeadlineItem {
    var reminderScope: DeadlineReminderScope {
        get {
            DeadlineReminderScope(rawValue: reminderScopeRaw ?? "") ?? .none
        }
        set {
            reminderScopeRaw = newValue.rawValue
        }
    }

    var customRepeatUnit: CustomRepeatUnit {
        CustomRepeatUnit(rawValue: customRepeatUnitRawValue) ?? .week
    }

    var normalizedCustomRepeatInterval: Int {
        max(customRepeatInterval, 1)
    }

    func customWeekdayValues(calendar: Calendar = .current) -> [Int] {
        let values = Array(Set(customRepeatWeekdayValues.filter { (1...7).contains($0) })).sorted()

        if !values.isEmpty {
            return values
        }

        return [calendar.component(.weekday, from: dueDate)]
    }

    func customMonthDayValues(calendar: Calendar = .current) -> [Int] {
        let values = Array(Set(customRepeatMonthDayValues.filter { (1...30).contains($0) })).sorted()

        if !values.isEmpty {
            return values
        }

        return [min(calendar.component(.day, from: dueDate), 30)]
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

enum DeadlineReminderScope: String, Codable, CaseIterable, Identifiable {
    case none
    case singleOccurrence
    case series

    var id: Self { self }
}

enum DeadlineReminderOption: String, CaseIterable, Identifiable {
    case atDueTime
    case fiveMinutesBefore
    case thirtyMinutesBefore
    case oneHourBefore
    case oneDayBefore
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .atDueTime:
            return "At due time"
        case .fiveMinutesBefore:
            return "5 min before"
        case .thirtyMinutesBefore:
            return "30 min before"
        case .oneHourBefore:
            return "1 hour before"
        case .oneDayBefore:
            return "1 day before"
        case .custom:
            return "Custom"
        }
    }

    func reminderDate(dueDate: Date, customDate: Date) -> Date {
        switch self {
        case .atDueTime:
            return dueDate
        case .fiveMinutesBefore:
            return dueDate.addingTimeInterval(-5 * 60)
        case .thirtyMinutesBefore:
            return dueDate.addingTimeInterval(-30 * 60)
        case .oneHourBefore:
            return dueDate.addingTimeInterval(-60 * 60)
        case .oneDayBefore:
            return dueDate.addingTimeInterval(-24 * 60 * 60)
        case .custom:
            return customDate
        }
    }

    static func inferred(remindAt: Date?, dueDate: Date) -> DeadlineReminderOption {
        guard let remindAt else {
            return .atDueTime
        }

        for option in DeadlineReminderOption.allCases where option != .custom {
            if abs(option.reminderDate(dueDate: dueDate, customDate: remindAt).timeIntervalSince(remindAt)) < 60 {
                return option
            }
        }

        return .custom
    }
}

enum DeadlineReminderDisplay {
    static func dateSummary(for date: Date, calendar: Calendar = .current) -> String {
        let time = DateFormatting.clockTime24Hour(date, calendar: calendar)

        if calendar.isDateInToday(date) {
            return "Today · \(time)"
        }

        if calendar.isDateInTomorrow(date) {
            return "Tomorrow · \(time)"
        }

        let currentYear = calendar.component(.year, from: Date())
        let dateYear = calendar.component(.year, from: date)

        if currentYear == dateYear {
            return "\(date.formatted(.dateTime.month(.abbreviated).day())) · \(time)"
        }

        return "\(date.formatted(.dateTime.year().month(.abbreviated).day())) · \(time)"
    }

    static func detailSummary(
        for deadline: DeadlineItem,
        displayedOccurrenceDueDate: Date? = nil,
        calendar: Calendar = .current
    ) -> String? {
        guard let remindAt = deadline.remindAt else {
            return nil
        }

        if deadline.repeatRule.isRepeating, deadline.reminderScope == .none {
            return nil
        }

        let occurrenceDueDate = displayedOccurrenceDueDate ?? deadline.reminderOccurrenceDate ?? deadline.dueDate
        let option = DeadlineReminderOption.inferred(
            remindAt: remindAt,
            dueDate: occurrenceDueDate
        )
        let reminderDate = option == .custom
            ? remindAt
            : option.reminderDate(dueDate: occurrenceDueDate, customDate: remindAt)

        return "\(dateSummary(for: reminderDate, calendar: calendar)) · \(option.title)"
    }
}

private extension Array where Element == Int {
    func sortedByDisplayWeekday() -> [Int] {
        let order = [2, 3, 4, 5, 6, 7, 1]
        return sorted {
            (order.firstIndex(of: $0) ?? Int.max) < (order.firstIndex(of: $1) ?? Int.max)
        }
    }
}
