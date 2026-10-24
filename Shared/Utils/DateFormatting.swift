import Foundation

enum DateFormatting {
    static func compactDayTitle(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    static func weekMonthTitle(
        from startDate: Date,
        through endDate: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("MMMM")

        let startTitle = formatter.string(from: startDate)
        let startMonth = calendar.dateComponents([.era, .year, .month], from: startDate)
        let endMonth = calendar.dateComponents([.era, .year, .month], from: endDate)
        guard startMonth != endMonth else {
            return startTitle
        }

        return "\(startTitle) – \(formatter.string(from: endDate))"
    }

    static func dayNumberTitle(
        _ date: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("d")
        return formatter.string(from: date)
    }

    static func timeRange(from startTime: Date, to endTime: Date) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened)
        return "\(startTime.formatted(style)) - \(endTime.formatted(style))"
    }

    /// Session labels use the original interval, even when the block is clipped to one day.
    static func sessionTimeRange(
        from startTime: Date,
        to endTime: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let timeStyle = Date.FormatStyle(
            date: .omitted,
            time: .shortened,
            locale: locale,
            calendar: calendar,
            timeZone: calendar.timeZone
        )
        let dayDifference = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: startTime),
            to: calendar.startOfDay(for: endTime)
        ).day ?? 0
        guard dayDifference >= 2 else {
            return "\(startTime.formatted(timeStyle)) - \(endTime.formatted(timeStyle))"
        }

        let dateFormatter = DateFormatter()
        dateFormatter.calendar = calendar
        dateFormatter.timeZone = calendar.timeZone
        dateFormatter.locale = locale
        let startYear = calendar.dateComponents([.era, .year], from: startTime)
        let endYear = calendar.dateComponents([.era, .year], from: endTime)
        dateFormatter.setLocalizedDateFormatFromTemplate(startYear == endYear ? "MMMd" : "yMMMd")
        return "\(dateFormatter.string(from: startTime)) \(startTime.formatted(timeStyle)) - \(dateFormatter.string(from: endTime)) \(endTime.formatted(timeStyle))"
    }

    static func hourLabel(_ hour: Int) -> String {
        String(format: "%02d:00", hour)
    }

    static func clockTime24Hour(_ date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return String(
            format: "%02d:%02d",
            components.hour ?? 0,
            components.minute ?? 0
        )
    }

    static func formatDurationShort(_ duration: TimeInterval) -> String {
        let totalMinutes = max(0, Int((duration / 60).rounded()))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours == 0 {
            return "\(minutes)m"
        }

        return "\(hours)h \(String(format: "%02d", minutes))m"
    }
}
