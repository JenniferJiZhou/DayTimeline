import SwiftUI

struct DeadlineListSectionView: View {
    var deadlines: [DeadlineItem]
    var showsEmptyState = false
    var onToggleCompletion: (DeadlineItem) -> Void
    var onEdit: (DeadlineItem) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DDL")
                .font(AppTypography.text(.headline))

            if deadlines.isEmpty {
                if showsEmptyState {
                    Text("No deadlines for this day.")
                        .font(AppTypography.text(.subheadline))
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(deadlines) { deadline in
                        deadlineRow(deadline)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func deadlineRow(_ deadline: DeadlineItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Button {
                onToggleCompletion(deadline)
            } label: {
                Image(
                    systemName: deadline.isCompleted
                        ? "checkmark.square.fill"
                        : "square"
                )
                .foregroundStyle(
                    deadline.isCompleted
                        ? Color.accentColor
                        : Color.secondary
                )
                .font(AppTypography.text(.body))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                deadline.isCompleted
                    ? "Mark \(deadline.title) incomplete"
                    : "Mark \(deadline.title) complete"
            )

            Button {
                onEdit(deadline)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Circle()
                        .fill(categoryColor(deadline.category))
                        .frame(width: 7, height: 7)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(deadline.title)
                            .font(AppTypography.text(.subheadline, weight: .medium))
                            .foregroundStyle(deadline.isCompleted ? .secondary : .primary)
                            .strikethrough(deadline.isCompleted)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        HStack(spacing: 6) {
                            Text(deadline.category.displayName)
                            Text(DateFormatting.clockTime24Hour(deadline.dueDate))
                                .font(AppTypography.number(.caption))
                                .monospacedDigit()
                        }
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("View details for \(deadline.title)")
        }
        .padding(.vertical, 2)
    }

    private func categoryColor(_ category: DeadlineCategory) -> Color {
        CategoryColor.color(for: category.colorName)
    }
}
