import SwiftUI

struct DueBoardRowView: View {
    var deadline: DeadlineItem
    var isOverdue: Bool
    var referenceDate: Date
    var onToggleCompletion: () -> Void
    var onOpen: () -> Void

    private let calendar = Calendar.current

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggleCompletion) {
                Image(systemName: deadline.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(deadline.isCompleted ? Color.secondary : Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(deadline.isCompleted ? "Mark incomplete" : "Mark complete")

            Button(action: onOpen) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(deadline.title)
                            .font(AppTypography.text(.subheadline, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        HStack(spacing: 6) {
                            Circle()
                                .fill(categoryColor(deadline.category.colorName))
                                .frame(width: 6, height: 6)

                            Text(deadline.category.displayName)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(dueLabel)
                        .font(AppTypography.text(.caption, weight: .semibold))
                        .foregroundStyle(isOverdue ? .red : .secondary)
                        .frame(minWidth: 118, alignment: .trailing)

                    SevenDayDeadlineStripView(
                        dueDate: deadline.dueDate,
                        referenceDate: referenceDate,
                        isOverdue: isOverdue
                    )
                    .frame(width: 184)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var dueLabel: String {
        if isOverdue {
            return "Overdue · \(formattedDueDate)"
        }

        if calendar.isDate(deadline.dueDate, inSameDayAs: referenceDate) {
            return "Today"
        }

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate),
           calendar.isDate(deadline.dueDate, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }

        return deadline.dueDate.formatted(.dateTime.month(.abbreviated).day())
    }

    private var formattedDueDate: String {
        let currentYear = calendar.component(.year, from: Date())
        let dueYear = calendar.component(.year, from: deadline.dueDate)

        if dueYear == currentYear {
            return deadline.dueDate.formatted(.dateTime.month(.abbreviated).day())
        }

        return deadline.dueDate.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private func categoryColor(_ colorName: String) -> Color {
        CategoryColor.color(for: colorName)
    }
}
