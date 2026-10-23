import Foundation
import SwiftUI

struct CustomSelectionView: View {
    @Binding var selectionMode: CustomSelectionMode
    @Binding var selectedDates: Set<Date>
    @Binding var selectedWeekStarts: Set<Date>
    @Environment(\.dismiss) private var dismiss
    @State private var displayedMonth = Date()

    private let calendar: Calendar
    private let wideLayoutThreshold: CGFloat = 700

    init(
        selectionMode: Binding<CustomSelectionMode>,
        selectedDates: Binding<Set<Date>>,
        selectedWeekStarts: Binding<Set<Date>>,
        calendar: Calendar = .current
    ) {
        _selectionMode = selectionMode
        _selectedDates = selectedDates
        _selectedWeekStarts = selectedWeekStarts
        self.calendar = calendar
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { proxy in
                    ScrollView(.vertical) {
                        adaptiveContent(for: proxy.size.width)
                            .frame(maxWidth: .infinity, alignment: .top)
                    }
                    .scrollIndicators(.visible)
                }

                Divider()

                bottomDoneButton
            }
            .navigationTitle("Custom Selection")
        }
        .frame(
            minWidth: 320,
            idealWidth: 860,
            idealHeight: 680
        )
        .presentationDetents([.large])
        .calendarControlTint()
        .onAppear {
            normalizeSelections()
        }
    }

    @ViewBuilder
    private func adaptiveContent(for width: CGFloat) -> some View {
        if width >= wideLayoutThreshold {
            HStack(alignment: .top, spacing: 0) {
                selectionSummary
                    .frame(width: 280)

                Divider()

                monthCalendar
            }
        } else {
            VStack(spacing: 0) {
                selectionSummary

                Divider()

                monthCalendar
            }
        }
    }

    private var selectionSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Selection Mode", selection: $selectionMode) {
                Text("Date").tag(CustomSelectionMode.dates)
                Text("Week").tag(CustomSelectionMode.weeks)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(selectionCountText)
                .font(AppTypography.text(.subheadline, weight: .medium))
                .foregroundStyle(isAtSelectionLimit ? .orange : .secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var bottomDoneButton: some View {
        HStack {
            Spacer()

            Button("Done") {
                dismiss()
            }
            .calendarProminentButtonStyle()
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var monthCalendar: some View {
        VStack(spacing: 0) {
            monthHeader

            Divider()

            VStack(spacing: 6) {
                weekdayHeader

                LazyVGrid(columns: dayColumns, spacing: 5) {
                    ForEach(calendarDates, id: \.self) { date in
                        dateButton(for: date)
                    }
                }
            }
            .padding()
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var monthHeader: some View {
        HStack(spacing: 8) {
            Button {
                moveMonth(by: -1)
            } label: {
                Label("Previous Month", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Text(monthTitle)
                .font(AppTypography.text(.headline))
                .lineLimit(1)

            Button {
                moveMonth(by: 1)
            } label: {
                Label("Next Month", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Spacer()

            Button("This Month") {
                displayedMonth = Date()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var weekdayHeader: some View {
        LazyVGrid(columns: dayColumns, spacing: 5) {
            ForEach(Array(orderedWeekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 20)
            }
        }
    }

    private func dateButton(for date: Date) -> some View {
        let isSelected = isSelected(date)
        let isInDisplayedMonth = calendar.isDate(
            date,
            equalTo: displayedMonth,
            toGranularity: .month
        )

        return Button {
            toggleSelection(for: date)
        } label: {
            Text("\(calendar.component(.day, from: date))")
                .font(AppTypography.number(.body))
                .frame(maxWidth: .infinity, minHeight: 34)
                .foregroundStyle(dateForegroundStyle(
                    isSelected: isSelected,
                    isInDisplayedMonth: isInDisplayedMonth
                ))
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: selectionMode == .weeks ? 6 : 17)
                            .fill(Color.accentColor)
                    } else if calendar.isDateInToday(date) {
                        Circle()
                            .stroke(Color.accentColor, lineWidth: 1.5)
                            .padding(3)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(date: .long, time: .omitted))
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }

    private var monthTitle: String {
        displayedMonth.formatted(.dateTime.month(.wide).year())
    }

    private var monthStart: Date {
        calendar.dateInterval(of: .month, for: displayedMonth)?.start
            ?? calendar.startOfDay(for: displayedMonth)
    }

    private var calendarDates: [Date] {
        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingDayCount = (firstWeekday - calendar.firstWeekday + 7) % 7
        let gridStart = calendar.date(
            byAdding: .day,
            value: -leadingDayCount,
            to: monthStart
        ) ?? monthStart

        return (0..<42).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: gridStart).map {
                calendar.startOfDay(for: $0)
            }
        }
    }

    private var orderedWeekdaySymbols: [String] {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        guard !symbols.isEmpty else {
            return []
        }

        let firstIndex = min(max(calendar.firstWeekday - 1, 0), symbols.count - 1)
        return (0..<symbols.count).map { offset in
            symbols[(firstIndex + offset) % symbols.count]
        }
    }

    private var dayColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 5), count: 7)
    }

    private var selectedCount: Int {
        switch selectionMode {
        case .dates:
            selectedDates.count
        case .weeks:
            selectedWeekStarts.count
        }
    }

    private var selectionCountText: String {
        let unit: String
        switch selectionMode {
        case .dates:
            unit = "days"
        case .weeks:
            unit = "weeks"
        }

        return "Selected \(selectedCount) / \(selectionMode.maximumSelectionCount) \(unit)"
    }

    private var isAtSelectionLimit: Bool {
        selectedCount >= selectionMode.maximumSelectionCount
    }

    private func isSelected(_ date: Date) -> Bool {
        switch selectionMode {
        case .dates:
            selectedDates.contains(normalizedDate(date))
        case .weeks:
            selectedWeekStarts.contains(startOfWeek(for: date))
        }
    }

    private func toggleSelection(for date: Date) {
        switch selectionMode {
        case .dates:
            let normalizedDate = normalizedDate(date)
            if selectedDates.contains(normalizedDate) {
                selectedDates.remove(normalizedDate)
            } else if selectedDates.count < CustomSelectionMode.dates.maximumSelectionCount {
                selectedDates.insert(normalizedDate)
            }

        case .weeks:
            let weekStart = startOfWeek(for: date)
            if selectedWeekStarts.contains(weekStart) {
                selectedWeekStarts.remove(weekStart)
            } else if selectedWeekStarts.count < CustomSelectionMode.weeks.maximumSelectionCount {
                selectedWeekStarts.insert(weekStart)
            }
        }
    }

    private func moveMonth(by offset: Int) {
        displayedMonth = calendar.date(byAdding: .month, value: offset, to: monthStart)
            ?? displayedMonth
    }

    private func normalizedDate(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    private func startOfWeek(for date: Date) -> Date {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start
            ?? normalizedDate(date)
        return normalizedDate(start)
    }

    private func normalizeSelections() {
        selectedDates = Set(
            selectedDates
                .map(normalizedDate)
                .sorted()
                .prefix(CustomSelectionMode.dates.maximumSelectionCount)
        )
        selectedWeekStarts = Set(
            selectedWeekStarts
                .map(startOfWeek)
                .sorted()
                .prefix(CustomSelectionMode.weeks.maximumSelectionCount)
        )
    }

    private func dateForegroundStyle(
        isSelected: Bool,
        isInDisplayedMonth: Bool
    ) -> Color {
        if isSelected {
            return .white
        }

        return isInDisplayedMonth ? .primary : .secondary
    }
}
