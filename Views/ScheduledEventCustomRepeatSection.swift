import SwiftUI

struct ScheduledEventCustomRepeatSection: View {
    @Binding var interval: Int
    @Binding var unit: CustomRepeatUnit
    @Binding var weekdayValues: Set<Int>
    @Binding var monthDayValues: Set<Int>

    var startTime: Date

    private let calendar = Calendar.current
    private let weekdayOptions: [(value: Int, title: String)] = [
        (2, "Mon"),
        (3, "Tue"),
        (4, "Wed"),
        (5, "Thu"),
        (6, "Fri"),
        (7, "Sat"),
        (1, "Sun"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom Repeat")
                .font(AppTypography.text(.subheadline, weight: .semibold))

            HStack(alignment: .center, spacing: 10) {
                Text("Repeat every")

                Stepper(value: $interval, in: 1...99) {
                    Text("\(max(interval, 1))")
                        .font(AppTypography.number(.body))
                        .monospacedDigit()
                        .frame(minWidth: 24, alignment: .leading)
                }
                .fixedSize()

                Picker("Repeat Unit", selection: $unit) {
                    ForEach(CustomRepeatUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            switch unit {
            case .day:
                Text("Repeats every \(max(interval, 1)) \(unit.label(for: max(interval, 1))).")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)

            case .week:
                VStack(alignment: .leading, spacing: 8) {
                    Text("On")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 44), spacing: 6)],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(weekdayOptions, id: \.value) { option in
                            chipButton(
                                option.title,
                                isSelected: weekdayValues.contains(option.value)
                            ) {
                                toggleWeekday(option.value)
                            }
                        }
                    }
                }

            case .month:
                VStack(alignment: .leading, spacing: 8) {
                    Text("On day")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 34), spacing: 6)],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(1...30, id: \.self) { day in
                            chipButton(
                                "\(day)",
                                isSelected: monthDayValues.contains(day)
                            ) {
                                toggleMonthDay(day)
                            }
                        }
                    }
                }

            case .year:
                Text("Repeats on the original month and day.")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .onAppear(perform: ensureDefaults)
        .onChange(of: startTime) { _, _ in
            ensureDefaults()
        }
        .onChange(of: interval) { _, newValue in
            if newValue < 1 {
                interval = 1
            }
        }
    }

    private func chipButton(
        _ title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(AppTypography.text(.caption, weight: .semibold))
                .lineLimit(1)
                .frame(minWidth: 28)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                .background(
                    isSelected
                        ? Color.accentColor.opacity(0.16)
                        : Color.secondary.opacity(0.10),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    private func toggleWeekday(_ value: Int) {
        if weekdayValues.contains(value) {
            if weekdayValues.count > 1 {
                weekdayValues.remove(value)
            }
        } else {
            weekdayValues.insert(value)
        }
    }

    private func toggleMonthDay(_ value: Int) {
        if monthDayValues.contains(value) {
            if monthDayValues.count > 1 {
                monthDayValues.remove(value)
            }
        } else {
            monthDayValues.insert(value)
        }
    }

    private func ensureDefaults() {
        interval = max(interval, 1)

        if weekdayValues.isEmpty {
            weekdayValues.insert(calendar.component(.weekday, from: startTime))
        }

        if monthDayValues.isEmpty {
            monthDayValues.insert(min(calendar.component(.day, from: startTime), 30))
        }
    }
}
