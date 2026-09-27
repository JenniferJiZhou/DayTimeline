import SwiftUI

struct SevenDayDeadlineStripView: View {
    var dueDate: Date
    var referenceDate: Date = Date()
    var isOverdue: Bool = false

    private let calendar = Calendar.current

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { offset in
                let day = day(for: offset)
                Text(dayNumber(for: day))
                    .font(AppTypography.dateHeader(.caption2, weight: markerWeight(for: day)))
                    .foregroundStyle(foregroundStyle(for: day))
                    .frame(maxWidth: .infinity, minHeight: 22)
                    .background(backgroundStyle(for: day), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(borderStyle(for: day), lineWidth: 1)
                    }
                    .accessibilityLabel(accessibilityLabel(for: day))
            }
        }
    }

    private func day(for offset: Int) -> Date {
        calendar.date(
            byAdding: .day,
            value: offset,
            to: calendar.startOfDay(for: referenceDate)
        ) ?? referenceDate
    }

    private func dayNumber(for day: Date) -> String {
        day.formatted(.dateTime.day())
    }

    private func markerWeight(for day: Date) -> Font.Weight {
        isDueDay(day) || (isOverdue && calendar.isDate(day, inSameDayAs: referenceDate))
            ? .bold
            : .medium
    }

    private func foregroundStyle(for day: Date) -> Color {
        if isDueDay(day) || (isOverdue && calendar.isDate(day, inSameDayAs: referenceDate)) {
            return .white
        }

        if isWorkableDay(day) {
            return .accentColor
        }

        return .secondary
    }

    private func backgroundStyle(for day: Date) -> Color {
        if isOverdue && calendar.isDate(day, inSameDayAs: referenceDate) {
            return .red
        }

        if isDueDay(day) {
            return .accentColor
        }

        if isWorkableDay(day) {
            return .accentColor.opacity(0.16)
        }

        return .secondary.opacity(0.08)
    }

    private func borderStyle(for day: Date) -> Color {
        if isDueDay(day) || (isOverdue && calendar.isDate(day, inSameDayAs: referenceDate)) {
            return .clear
        }

        if isWorkableDay(day) {
            return .accentColor.opacity(0.22)
        }

        return .secondary.opacity(0.12)
    }

    private func isDueDay(_ day: Date) -> Bool {
        !isOverdue && calendar.isDate(day, inSameDayAs: dueDate)
    }

    private func isWorkableDay(_ day: Date) -> Bool {
        let start = calendar.startOfDay(for: referenceDate)
        let dueStart = calendar.startOfDay(for: dueDate)
        let dayStart = calendar.startOfDay(for: day)

        return !isOverdue && dayStart >= start && dayStart < dueStart
    }

    private func accessibilityLabel(for day: Date) -> String {
        if isDueDay(day) {
            return "Due \(day.formatted(.dateTime.month(.abbreviated).day()))"
        }

        if isOverdue && calendar.isDate(day, inSameDayAs: referenceDate) {
            return "Overdue"
        }

        if isWorkableDay(day) {
            return "Workable day \(day.formatted(.dateTime.month(.abbreviated).day()))"
        }

        return day.formatted(.dateTime.month(.abbreviated).day())
    }
}
