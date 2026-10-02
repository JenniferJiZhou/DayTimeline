import Foundation
import SwiftUI

struct StatsView: View {
    @ObservedObject var store: CalendarStore

    private let calendar: Calendar

    init(store: CalendarStore, calendar: Calendar = .current) {
        self.store = store
        self.calendar = calendar
    }

    var body: some View {
        let _ = BodyEvaluationCounter.tick("StatsView")
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Actual sessions only. Scheduled events are not included yet.")
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                statsCard(
                    title: "Today",
                    subtitle: DateFormatting.compactDayTitle(Date()),
                    interval: todayInterval
                )

                statsCard(
                    title: "This Week",
                    subtitle: weekSubtitle,
                    interval: weekInterval
                )
            }
            .padding()
        }
        .navigationTitle("")
    }

    private var todayInterval: DateInterval {
        let now = Date()
        return calendar.dateInterval(of: .day, for: now)
            ?? DateInterval(start: calendar.startOfDay(for: now), duration: 24 * 60 * 60)
    }

    private var weekInterval: DateInterval {
        calendar.dateInterval(of: .weekOfYear, for: Date()) ?? todayInterval
    }

    private var weekSubtitle: String {
        let displayEnd = calendar.date(byAdding: .second, value: -1, to: weekInterval.end)
            ?? weekInterval.end
        return "\(DateFormatting.compactDayTitle(weekInterval.start)) - \(DateFormatting.compactDayTitle(displayEnd))"
    }

    private func statsCard(title: String, subtitle: String, interval: DateInterval) -> some View {
        let total = store.totalActualDuration(in: interval)
        let rows = categoryRows(in: interval)

        return GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Total logged")
                        .font(AppTypography.text(.subheadline))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(DateFormatting.formatDurationShort(total))
                        .font(AppTypography.number(.title3, weight: .semibold))
                        .monospacedDigit()
                }

                Divider()

                if rows.isEmpty {
                    Text("No actual sessions logged.")
                        .font(AppTypography.text(.subheadline))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                } else {
                    ForEach(rows) { row in
                        categoryDurationRow(row)
                    }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppTypography.text(.headline))
                Text(subtitle)
                    .font(AppTypography.dateHeader(.caption))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func categoryRows(in interval: DateInterval) -> [CategoryDurationRow] {
        store.actualDurationByCategory(in: interval).map { row in
            CategoryDurationRow(category: row.category, duration: row.duration)
        }
    }

    private func categoryDurationRow(_ row: CategoryDurationRow) -> some View {
        HStack(spacing: 10) {
            Image(systemName: row.category.symbolName)
                .foregroundStyle(.secondary)
                .frame(width: 22)

            Text(row.category.name)
                .lineLimit(1)

            Spacer()

            Text(DateFormatting.formatDurationShort(row.duration))
                .font(AppTypography.number(.subheadline))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(AppTypography.text(.subheadline))
    }
}

private struct CategoryDurationRow: Identifiable {
    var category: LifeCategory
    var duration: TimeInterval

    var id: UUID {
        category.id
    }
}
