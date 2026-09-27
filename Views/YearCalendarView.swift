import Foundation
import SwiftUI

struct YearCalendarView: View {
    @Binding var anchorDate: Date

    private let calendar: Calendar
    private let onSelectDay: (Date) -> Void
    private let onSelectMonth: (Date) -> Void
    private let gridSpacing: CGFloat = 12

    init(
        anchorDate: Binding<Date>,
        calendar: Calendar = .current,
        onSelectDay: @escaping (Date) -> Void = { _ in },
        onSelectMonth: @escaping (Date) -> Void = { _ in }
    ) {
        _anchorDate = anchorDate
        self.calendar = calendar
        self.onSelectDay = onSelectDay
        self.onSelectMonth = onSelectMonth
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            GeometryReader { proxy in
                let columns = gridColumns(for: proxy.size.width)

                ScrollView(.vertical) {
                    LazyVGrid(columns: columns, spacing: gridSpacing) {
                        ForEach(monthStarts, id: \.self) { monthStart in
                            YearMonthCard(
                                monthStart: monthStart,
                                calendar: calendar,
                                weekdaySymbols: orderedWeekdaySymbols,
                                onSelectDay: onSelectDay,
                                onSelectMonth: onSelectMonth
                            )
                        }
                    }
                    .padding()
                }
                .scrollIndicators(.visible)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                moveYear(by: -1)
            } label: {
                Label("Previous Year", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Text(yearTitle)
                .font(AppTypography.dateHeader(.headline))
                .monospacedDigit()

            Button {
                moveYear(by: 1)
            } label: {
                Label("Next Year", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Spacer()

            Button("This Year") {
                anchorDate = Date()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var yearTitle: String {
        anchorDate.formatted(.dateTime.year())
    }

    private var yearStart: Date {
        calendar.dateInterval(of: .year, for: anchorDate)?.start
            ?? calendar.startOfDay(for: anchorDate)
    }

    private var monthStarts: [Date] {
        (0..<12).compactMap { monthOffset in
            calendar.date(byAdding: .month, value: monthOffset, to: yearStart)
        }
    }

    private var orderedWeekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard !symbols.isEmpty else {
            return []
        }

        let firstIndex = min(max(calendar.firstWeekday - 1, 0), symbols.count - 1)
        return (0..<symbols.count).map { offset in
            symbols[(firstIndex + offset) % symbols.count]
        }
    }

    private func gridColumns(for width: CGFloat) -> [GridItem] {
        let columnCount: Int

        if width < 300 {
            columnCount = 1
        } else if width < 720 {
            columnCount = 2
        } else if width < 1_080 {
            columnCount = 3
        } else {
            columnCount = 4
        }

        return Array(
            repeating: GridItem(.flexible(), spacing: gridSpacing),
            count: columnCount
        )
    }

    private func moveYear(by offset: Int) {
        anchorDate = calendar.date(byAdding: .year, value: offset, to: anchorDate)
            ?? anchorDate
    }
}

private struct YearMonthCard: View {
    var monthStart: Date
    var calendar: Calendar
    var weekdaySymbols: [String]
    var onSelectDay: (Date) -> Void
    var onSelectMonth: (Date) -> Void

    private let daySpacing: CGFloat = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                onSelectMonth(monthStart)
            } label: {
                Text(monthTitle)
                    .font(AppTypography.dateHeader(.subheadline, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens this month in Month view")

            LazyVGrid(columns: dayColumns, spacing: daySpacing) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(AppTypography.dateHeader(.caption2, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 16)
                }

                ForEach(Array(daySlots.enumerated()), id: \.offset) { _, date in
                    if let date {
                        Button {
                            onSelectDay(date)
                        } label: {
                            Text("\(calendar.component(.day, from: date))")
                                .font(AppTypography.dateHeader(.caption2))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity, minHeight: 19)
                                .background {
                                    if calendar.isDateInToday(date) {
                                        Circle()
                                            .fill(.blue.opacity(0.18))
                                    }
                                }
                                .foregroundStyle(calendar.isDateInToday(date) ? .blue : .primary)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            date.formatted(date: .long, time: .omitted)
                        )
                    } else {
                        Color.clear
                            .frame(minHeight: 19)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(9)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
        }
    }

    private var monthTitle: String {
        monthStart.formatted(.dateTime.month(.wide))
    }

    private var dayColumns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: daySpacing),
            count: 7
        )
    }

    private var daySlots: [Date?] {
        guard let dayRange = calendar.range(of: .day, in: .month, for: monthStart) else {
            return []
        }

        let monthWeekday = calendar.component(.weekday, from: monthStart)
        let leadingBlankCount = (monthWeekday - calendar.firstWeekday + 7) % 7
        var slots = Array<Date?>(repeating: nil, count: leadingBlankCount)

        for dayOffset in 0..<dayRange.count {
            if let date = calendar.date(byAdding: .day, value: dayOffset, to: monthStart) {
                slots.append(calendar.startOfDay(for: date))
            }
        }

        while slots.count < 42 {
            slots.append(nil)
        }

        return slots
    }
}
