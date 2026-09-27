import Foundation

struct DeadlineOccurrence: Identifiable, Hashable {
    var deadline: DeadlineItem
    var occurrenceDueDate: Date
    var isCompleted: Bool
    var isRepeating: Bool

    var id: String {
        let timestamp = occurrenceDueDate.timeIntervalSinceReferenceDate
        return "deadline-\(deadline.id.uuidString)-\(timestamp)"
    }

    var displayDeadline: DeadlineItem {
        var item = deadline
        item.dueDate = occurrenceDueDate
        item.isCompleted = isCompleted
        return item
    }
}

enum DeadlineRecurrence {
    static func occurrences(
        for deadline: DeadlineItem,
        in interval: DateInterval,
        calendar: Calendar = .current
    ) -> [DeadlineOccurrence] {
        switch deadline.repeatRule {
        case .none:
            guard deadline.dueDate >= interval.start,
                  deadline.dueDate < interval.end
            else {
                return []
            }

            return [
                DeadlineOccurrence(
                    deadline: deadline,
                    occurrenceDueDate: deadline.dueDate,
                    isCompleted: deadline.isCompleted,
                    isRepeating: false
                ),
            ]
        case .daily:
            return repeatingOccurrences(for: deadline, in: interval, component: .day, step: 1, calendar: calendar)
        case .weekly:
            return repeatingOccurrences(for: deadline, in: interval, component: .day, step: 7, calendar: calendar)
        case .biweekly:
            return repeatingOccurrences(for: deadline, in: interval, component: .day, step: 14, calendar: calendar)
        case .custom:
            return customOccurrences(for: deadline, in: interval, calendar: calendar)
        }
    }

    private static func repeatingOccurrences(
        for deadline: DeadlineItem,
        in interval: DateInterval,
        component: Calendar.Component,
        step: Int,
        calendar: Calendar
    ) -> [DeadlineOccurrence] {
        var occurrenceDueDate = deadline.dueDate

        while occurrenceDueDate < interval.start {
            guard let nextDueDate = calendar.date(
                byAdding: component,
                value: step,
                to: occurrenceDueDate
            ) else {
                return []
            }

            occurrenceDueDate = nextDueDate
        }

        var occurrences: [DeadlineOccurrence] = []

        while occurrenceDueDate < interval.end {
            if let repeatEndDate = deadline.repeatEndDate, occurrenceDueDate >= repeatEndDate {
                break
            }

            if !deadline.excludesOccurrence(dueAt: occurrenceDueDate) {
                occurrences.append(
                    DeadlineOccurrence(
                        deadline: deadline,
                        occurrenceDueDate: occurrenceDueDate,
                        isCompleted: deadline.isOccurrenceCompleted(dueAt: occurrenceDueDate),
                        isRepeating: true
                    )
                )
            }

            guard let nextDueDate = calendar.date(
                byAdding: component,
                value: step,
                to: occurrenceDueDate
            ) else {
                break
            }

            occurrenceDueDate = nextDueDate
        }

        return occurrences
    }

    private static func customOccurrences(
        for deadline: DeadlineItem,
        in interval: DateInterval,
        calendar: Calendar
    ) -> [DeadlineOccurrence] {
        switch deadline.customRepeatUnit {
        case .day:
            return repeatingOccurrences(
                for: deadline,
                in: interval,
                component: .day,
                step: deadline.normalizedCustomRepeatInterval,
                calendar: calendar
            )

        case .week:
            return customWeeklyOccurrences(for: deadline, in: interval, calendar: calendar)

        case .month:
            return customMonthlyOccurrences(for: deadline, in: interval, calendar: calendar)

        case .year:
            return customYearlyOccurrences(for: deadline, in: interval, calendar: calendar)
        }
    }

    private static func customWeeklyOccurrences(
        for deadline: DeadlineItem,
        in interval: DateInterval,
        calendar: Calendar
    ) -> [DeadlineOccurrence] {
        guard let anchorWeekStart = calendar.dateInterval(of: .weekOfYear, for: deadline.dueDate)?.start else {
            return []
        }

        let intervalStep = deadline.normalizedCustomRepeatInterval
        let selectedWeekdays = Set(deadline.customWeekdayValues(calendar: calendar))

        return candidateDays(in: interval, calendar: calendar).compactMap { day in
            guard selectedWeekdays.contains(calendar.component(.weekday, from: day)),
                  let weekStart = calendar.dateInterval(of: .weekOfYear, for: day)?.start
            else {
                return nil
            }

            let weeksFromAnchor = calendar.dateComponents(
                [.weekOfYear],
                from: anchorWeekStart,
                to: weekStart
            ).weekOfYear ?? 0

            guard weeksFromAnchor >= 0, weeksFromAnchor % intervalStep == 0,
                  let occurrenceDueDate = occurrenceDueDate(on: day, matching: deadline.dueDate, calendar: calendar)
            else {
                return nil
            }

            return occurrence(for: deadline, dueDate: occurrenceDueDate, in: interval)
        }
    }

    private static func customMonthlyOccurrences(
        for deadline: DeadlineItem,
        in interval: DateInterval,
        calendar: Calendar
    ) -> [DeadlineOccurrence] {
        guard let anchorMonthStart = calendar.dateInterval(of: .month, for: deadline.dueDate)?.start else {
            return []
        }

        let intervalStep = deadline.normalizedCustomRepeatInterval
        let selectedDays = Set(deadline.customMonthDayValues(calendar: calendar))

        return candidateDays(in: interval, calendar: calendar).compactMap { day in
            guard selectedDays.contains(calendar.component(.day, from: day)),
                  let monthStart = calendar.dateInterval(of: .month, for: day)?.start
            else {
                return nil
            }

            let monthsFromAnchor = calendar.dateComponents(
                [.month],
                from: anchorMonthStart,
                to: monthStart
            ).month ?? 0

            guard monthsFromAnchor >= 0, monthsFromAnchor % intervalStep == 0,
                  let occurrenceDueDate = occurrenceDueDate(on: day, matching: deadline.dueDate, calendar: calendar)
            else {
                return nil
            }

            return occurrence(for: deadline, dueDate: occurrenceDueDate, in: interval)
        }
    }

    private static func customYearlyOccurrences(
        for deadline: DeadlineItem,
        in interval: DateInterval,
        calendar: Calendar
    ) -> [DeadlineOccurrence] {
        guard let anchorYearStart = calendar.dateInterval(of: .year, for: deadline.dueDate)?.start else {
            return []
        }

        let intervalStep = deadline.normalizedCustomRepeatInterval
        let dueComponents = calendar.dateComponents([.month, .day], from: deadline.dueDate)

        return candidateDays(in: interval, calendar: calendar).compactMap { day in
            let dayComponents = calendar.dateComponents([.month, .day], from: day)

            guard dayComponents.month == dueComponents.month,
                  dayComponents.day == dueComponents.day,
                  let yearStart = calendar.dateInterval(of: .year, for: day)?.start
            else {
                return nil
            }

            let yearsFromAnchor = calendar.dateComponents(
                [.year],
                from: anchorYearStart,
                to: yearStart
            ).year ?? 0

            guard yearsFromAnchor >= 0, yearsFromAnchor % intervalStep == 0,
                  let occurrenceDueDate = occurrenceDueDate(on: day, matching: deadline.dueDate, calendar: calendar)
            else {
                return nil
            }

            return occurrence(for: deadline, dueDate: occurrenceDueDate, in: interval)
        }
    }

    private static func occurrence(
        for deadline: DeadlineItem,
        dueDate occurrenceDueDate: Date,
        in interval: DateInterval
    ) -> DeadlineOccurrence? {
        guard occurrenceDueDate >= deadline.dueDate,
              occurrenceDueDate >= interval.start,
              occurrenceDueDate < interval.end,
              !deadline.excludesOccurrence(dueAt: occurrenceDueDate)
        else {
            return nil
        }

        if let repeatEndDate = deadline.repeatEndDate, occurrenceDueDate >= repeatEndDate {
            return nil
        }

        return DeadlineOccurrence(
            deadline: deadline,
            occurrenceDueDate: occurrenceDueDate,
            isCompleted: deadline.isOccurrenceCompleted(dueAt: occurrenceDueDate),
            isRepeating: true
        )
    }

    private static func occurrenceDueDate(
        on day: Date,
        matching timeSource: Date,
        calendar: Calendar
    ) -> Date? {
        let dayComponents = calendar.dateComponents([.year, .month, .day], from: day)
        let timeComponents = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: timeSource)

        var components = DateComponents()
        components.calendar = calendar
        components.year = dayComponents.year
        components.month = dayComponents.month
        components.day = dayComponents.day
        components.hour = timeComponents.hour
        components.minute = timeComponents.minute
        components.second = timeComponents.second
        components.nanosecond = timeComponents.nanosecond

        return calendar.date(from: components)
    }

    private static func candidateDays(
        in interval: DateInterval,
        calendar: Calendar
    ) -> [Date] {
        var days: [Date] = []
        var day = calendar.startOfDay(for: interval.start)

        while day < interval.end {
            days.append(day)

            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else {
                break
            }

            day = nextDay
        }

        return days
    }
}

extension DeadlineItem {
    func isOccurrenceCompleted(dueAt occurrenceDueDate: Date) -> Bool {
        completedOccurrenceDueDateValues.contains(
            occurrenceDueDate.timeIntervalSinceReferenceDate
        )
    }

    func excludesOccurrence(dueAt occurrenceDueDate: Date) -> Bool {
        excludedOccurrenceDueDateValues.contains(
            occurrenceDueDate.timeIntervalSinceReferenceDate
        )
    }
}
