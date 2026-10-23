import CoreGraphics
import Foundation

struct ScheduledEventOccurrence: Identifiable, Hashable {
    var event: ScheduledEvent
    var occurrenceStartTime: Date
    var occurrenceEndTime: Date

    var isArchived: Bool { event.isArchived(startingAt: occurrenceStartTime) }

    var id: String {
        let timestamp = occurrenceStartTime.timeIntervalSinceReferenceDate
        return "scheduled-\(event.id.uuidString)-\(timestamp)"
    }
}

/// Presentation-only columns. The underlying occurrences retain their identities
/// even when consecutive same-title/category records share one visible band.
struct WeekAllDayColumn {
    var date: Date
    var memoRowCount: Int
    var occurrences: [ScheduledEventOccurrence]
}

struct WeekAllDaySpan: Identifiable {
    var startColumn: Int
    var endColumnExclusive: Int
    var row: Int = 0
    var occurrences: [ScheduledEventOccurrence]

    var id: String { "\(occurrences[0].id)-column-\(startColumn)" }

    func frame(columnWidth: CGFloat, rowHeight: CGFloat, rowSpacing: CGFloat,
               topInset: CGFloat, horizontalInset: CGFloat) -> CGRect {
        let x = CGFloat(startColumn) * columnWidth + horizontalInset
        let y = topInset + CGFloat(row) * (rowHeight + rowSpacing)
        let width = CGFloat(endColumnExclusive - startColumn) * columnWidth - horizontalInset * 2
        return CGRect(x: x, y: y, width: Swift.max(width, 0), height: rowHeight)
    }

    /// x is in the whole week's coordinate space, not the label's local space.
    func occurrence(atX x: CGFloat, columnWidth: CGFloat) -> ScheduledEventOccurrence? {
        guard columnWidth > 0, x.isFinite else { return nil }
        let column = floor(x / columnWidth)
        guard column >= CGFloat(startColumn), column < CGFloat(endColumnExclusive) else { return nil }
        return occurrences[Int(column) - startColumn]
    }
}

struct WeekAllDayLayout {
    var spans: [WeekAllDaySpan]
    var rowCounts: [Int]

    private struct Key: Hashable {
        var title: String
        var categoryID: UUID
    }

    static func make(columns: [WeekAllDayColumn], calendar: Calendar) -> Self {
        var spans: [WeekAllDaySpan] = []
        var previous: [Key: [Int]] = [:]
        for (columnIndex, column) in columns.enumerated() {
            if columnIndex > 0,
               let nextDay = calendar.date(byAdding: .day, value: 1, to: columns[columnIndex - 1].date),
               !calendar.isDate(nextDay, inSameDayAs: column.date) {
                previous = [:]
            }
            var current: [Key: [Int]] = [:]
            for occurrence in column.occurrences.sorted(by: { $0.id < $1.id }) {
                let key = Key(title: occurrence.event.title, categoryID: occurrence.event.category.id)
                let duplicateIndex = current[key, default: []].count
                let spanIndex: Int
                if let prior = previous[key], duplicateIndex < prior.count {
                    spanIndex = prior[duplicateIndex]
                    spans[spanIndex].endColumnExclusive = columnIndex + 1
                    spans[spanIndex].occurrences.append(occurrence)
                } else {
                    spanIndex = spans.count
                    spans.append(WeekAllDaySpan(startColumn: columnIndex, endColumnExclusive: columnIndex + 1,
                                                occurrences: [occurrence]))
                }
                current[key, default: []].append(spanIndex)
            }
            previous = current
        }
        spans.sort {
            if $0.startColumn != $1.startColumn { return $0.startColumn < $1.startColumn }
            if $0.endColumnExclusive != $1.endColumnExclusive { return $0.endColumnExclusive > $1.endColumnExclusive }
            let lhs = $0.occurrences[0], rhs = $1.occurrences[0]
            if lhs.event.title != rhs.event.title { return lhs.event.title < rhs.event.title }
            return lhs.id < rhs.id
        }
        var rowCounts = columns.map { max($0.memoRowCount, 0) }
        var occupied = rowCounts.map { Set(0..<$0) }
        for index in spans.indices {
            let range = spans[index].startColumn..<spans[index].endColumnExclusive
            var row = range.map { max(columns[$0].memoRowCount, 0) }.max() ?? 0
            while range.contains(where: { occupied[$0].contains(row) }) { row += 1 }
            spans[index].row = row
            for column in range {
                occupied[column].insert(row)
                rowCounts[column] = max(rowCounts[column], row + 1)
            }
        }
        return Self(spans: spans, rowCounts: rowCounts)
    }
}

enum ScheduledEventRecurrence {
    static func occurrences(
        for event: ScheduledEvent,
        in interval: DateInterval,
        calendar: Calendar = .current
    ) -> [ScheduledEventOccurrence] {
        guard event.startTime < event.endTime else {
            return []
        }

        switch event.repeatRule {
        case .none:
            guard event.startTime < interval.end, event.endTime > interval.start else {
                return []
            }

            return [
                ScheduledEventOccurrence(
                    event: event,
                    occurrenceStartTime: event.startTime,
                    occurrenceEndTime: event.endTime
                ),
            ]
        case .daily:
            return repeatingOccurrences(for: event, in: interval, component: .day, step: 1, calendar: calendar)
        case .weekly:
            return repeatingOccurrences(for: event, in: interval, component: .day, step: 7, calendar: calendar)
        case .biweekly:
            return repeatingOccurrences(for: event, in: interval, component: .day, step: 14, calendar: calendar)
        case .custom:
            return customOccurrences(for: event, in: interval, calendar: calendar)
        }
    }

    private static func repeatingOccurrences(
        for event: ScheduledEvent,
        in interval: DateInterval,
        component: Calendar.Component,
        step: Int,
        calendar: Calendar
    ) -> [ScheduledEventOccurrence] {
        let duration = eventDuration(for: event, calendar: calendar)
        guard duration.visibleDuration > 0 else {
            return []
        }

        var occurrenceStart = event.startTime
        var occurrenceEnd = occurrenceEndTime(
            for: event,
            occurrenceStart: occurrenceStart,
            duration: duration,
            calendar: calendar
        )

        while occurrenceEnd <= interval.start {
            guard let nextStart = calendar.date(byAdding: component, value: step, to: occurrenceStart) else {
                return []
            }

            occurrenceStart = nextStart
            occurrenceEnd = occurrenceEndTime(
                for: event,
                occurrenceStart: occurrenceStart,
                duration: duration,
                calendar: calendar
            )
        }

        var occurrences: [ScheduledEventOccurrence] = []

        while occurrenceStart < interval.end {
            if let repeatEndDate = event.repeatEndDate, occurrenceStart >= repeatEndDate {
                break
            }

            if occurrenceStart < interval.end,
               occurrenceEnd > interval.start,
               !event.excludesOccurrence(startingAt: occurrenceStart)
            {
                occurrences.append(
                    ScheduledEventOccurrence(
                        event: event,
                        occurrenceStartTime: occurrenceStart,
                        occurrenceEndTime: occurrenceEnd
                    )
                )
            }

            guard let nextStart = calendar.date(byAdding: component, value: step, to: occurrenceStart) else {
                break
            }

            occurrenceStart = nextStart
            occurrenceEnd = occurrenceEndTime(
                for: event,
                occurrenceStart: occurrenceStart,
                duration: duration,
                calendar: calendar
            )
        }

        return occurrences
    }

    private static func customOccurrences(
        for event: ScheduledEvent,
        in interval: DateInterval,
        calendar: Calendar
    ) -> [ScheduledEventOccurrence] {
        let duration = eventDuration(for: event, calendar: calendar)
        guard duration.visibleDuration > 0 else {
            return []
        }

        switch event.customRepeatUnit {
        case .day:
            return repeatingOccurrences(
                for: event,
                in: interval,
                component: .day,
                step: event.normalizedCustomRepeatInterval,
                calendar: calendar
            )

        case .week:
            return customWeeklyOccurrences(
                for: event,
                in: interval,
                duration: duration,
                calendar: calendar
            )

        case .month:
            return customMonthlyOccurrences(
                for: event,
                in: interval,
                duration: duration,
                calendar: calendar
            )

        case .year:
            return customYearlyOccurrences(
                for: event,
                in: interval,
                duration: duration,
                calendar: calendar
            )
        }
    }

    private static func customWeeklyOccurrences(
        for event: ScheduledEvent,
        in interval: DateInterval,
        duration: ScheduledEventDuration,
        calendar: Calendar
    ) -> [ScheduledEventOccurrence] {
        guard let anchorWeekStart = calendar.dateInterval(of: .weekOfYear, for: event.startTime)?.start else {
            return []
        }

        let intervalStep = event.normalizedCustomRepeatInterval
        let selectedWeekdays = Set(event.customWeekdayValues(calendar: calendar))

        return candidateDays(in: interval, duration: duration, calendar: calendar).compactMap { day in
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
                  let occurrenceStart = occurrenceStart(on: day, matching: event.startTime, calendar: calendar)
            else {
                return nil
            }

            return occurrence(
                for: event,
                start: occurrenceStart,
                duration: duration,
                calendar: calendar,
                in: interval
            )
        }
    }

    private static func customMonthlyOccurrences(
        for event: ScheduledEvent,
        in interval: DateInterval,
        duration: ScheduledEventDuration,
        calendar: Calendar
    ) -> [ScheduledEventOccurrence] {
        guard let anchorMonthStart = calendar.dateInterval(of: .month, for: event.startTime)?.start else {
            return []
        }

        let intervalStep = event.normalizedCustomRepeatInterval
        let selectedDays = Set(event.customMonthDayValues(calendar: calendar))

        return candidateDays(in: interval, duration: duration, calendar: calendar).compactMap { day in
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
                  let occurrenceStart = occurrenceStart(on: day, matching: event.startTime, calendar: calendar)
            else {
                return nil
            }

            return occurrence(
                for: event,
                start: occurrenceStart,
                duration: duration,
                calendar: calendar,
                in: interval
            )
        }
    }

    private static func customYearlyOccurrences(
        for event: ScheduledEvent,
        in interval: DateInterval,
        duration: ScheduledEventDuration,
        calendar: Calendar
    ) -> [ScheduledEventOccurrence] {
        guard let anchorYearStart = calendar.dateInterval(of: .year, for: event.startTime)?.start else {
            return []
        }

        let intervalStep = event.normalizedCustomRepeatInterval
        let eventComponents = calendar.dateComponents([.month, .day], from: event.startTime)

        return candidateDays(in: interval, duration: duration, calendar: calendar).compactMap { day in
            let dayComponents = calendar.dateComponents([.month, .day], from: day)

            guard dayComponents.month == eventComponents.month,
                  dayComponents.day == eventComponents.day,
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
                  let occurrenceStart = occurrenceStart(on: day, matching: event.startTime, calendar: calendar)
            else {
                return nil
            }

            return occurrence(
                for: event,
                start: occurrenceStart,
                duration: duration,
                calendar: calendar,
                in: interval
            )
        }
    }

    private static func occurrence(
        for event: ScheduledEvent,
        start occurrenceStart: Date,
        duration: ScheduledEventDuration,
        calendar: Calendar,
        in interval: DateInterval
    ) -> ScheduledEventOccurrence? {
        let occurrenceEnd = occurrenceEndTime(
            for: event,
            occurrenceStart: occurrenceStart,
            duration: duration,
            calendar: calendar
        )

        guard occurrenceStart >= event.startTime,
              occurrenceStart < interval.end,
              occurrenceEnd > interval.start,
              !event.excludesOccurrence(startingAt: occurrenceStart)
        else {
            return nil
        }

        if let repeatEndDate = event.repeatEndDate, occurrenceStart >= repeatEndDate {
            return nil
        }

        return ScheduledEventOccurrence(
            event: event,
            occurrenceStartTime: occurrenceStart,
            occurrenceEndTime: occurrenceEnd
        )
    }

    private static func occurrenceStart(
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
        duration: ScheduledEventDuration,
        calendar: Calendar
    ) -> [Date] {
        let lookbackDays = max(Int(ceil(duration.visibleDuration / 86_400)), 1) + 1
        let firstDay = calendar.date(
            byAdding: .day,
            value: -lookbackDays,
            to: calendar.startOfDay(for: interval.start)
        ) ?? calendar.startOfDay(for: interval.start)

        var days: [Date] = []
        var day = firstDay

        while day < interval.end {
            days.append(day)

            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else {
                break
            }

            day = nextDay
        }

        return days
    }

    private static func eventDuration(
        for event: ScheduledEvent,
        calendar: Calendar
    ) -> ScheduledEventDuration {
        if event.isAllDay {
            let startDay = calendar.startOfDay(for: event.startTime)
            let endDay = calendar.startOfDay(for: event.endTime)
            let dayCount = max(
                calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0,
                1
            )

            return ScheduledEventDuration(
                timeInterval: Double(dayCount) * 86_400,
                allDayDayCount: dayCount
            )
        }

        return ScheduledEventDuration(
            timeInterval: event.endTime.timeIntervalSince(event.startTime),
            allDayDayCount: nil
        )
    }

    private static func occurrenceEndTime(
        for event: ScheduledEvent,
        occurrenceStart: Date,
        duration: ScheduledEventDuration,
        calendar: Calendar
    ) -> Date {
        if let dayCount = duration.allDayDayCount {
            let occurrenceStartDay = calendar.startOfDay(for: occurrenceStart)
            return calendar.date(
                byAdding: .day,
                value: dayCount,
                to: occurrenceStartDay
            ) ?? occurrenceStartDay.addingTimeInterval(duration.visibleDuration)
        }

        return occurrenceStart.addingTimeInterval(duration.timeInterval)
    }
}

private struct ScheduledEventDuration {
    var timeInterval: TimeInterval
    var allDayDayCount: Int?

    var visibleDuration: TimeInterval {
        if let allDayDayCount {
            return Double(allDayDayCount) * 86_400
        }

        return timeInterval
    }
}

extension ScheduledEvent {
    func excludesOccurrence(startingAt occurrenceStartTime: Date) -> Bool {
        let occurrenceValue = occurrenceStartTime.timeIntervalSinceReferenceDate

        return excludedOccurrenceStartTimes.contains { excludedDate in
            excludedDate.timeIntervalSinceReferenceDate == occurrenceValue
        }
    }
}
