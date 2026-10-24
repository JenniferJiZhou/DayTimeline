import SwiftUI

struct DeadlineDetailView: View {
    let store: CalendarStore
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingDeleteConfirmation = false

    var deadline: DeadlineItem
    var onEdit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let currentDeadline {
                    ScrollView {
                        detailContent(currentDeadline)
                    }
                } else {
                    MissingDeadlineView()
                }
            }

            Divider()

            HStack {
                if currentDeadline != nil {
                    Button("Delete", role: .destructive) {
                        isShowingDeleteConfirmation = true
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }

                Spacer()

                if currentDeadline != nil {
                    Button("Edit", action: onEdit)
                        .buttonStyle(.bordered)
                }
            }
            .padding()
        }
        .calendarControlTint(inheritedOnly: true)
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            if isRepeatingDeadline {
                Button("Delete This Deadline", role: .destructive) {
                    store.deleteDeadlineOccurrence(deadline)
                    dismiss()
                }

                Button("Delete This and Future Deadlines", role: .destructive) {
                    store.deleteDeadlineOccurrencesFrom(deadline)
                    dismiss()
                }
            } else {
                Button("Delete DDL", role: .destructive) {
                    store.deleteDeadline(id: deadline.id)
                    dismiss()
                }
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone.")
        }
    }

    private func detailContent(_ deadline: DeadlineItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(deadline.title)
                            .font(AppTypography.text(.title2, weight: .semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)

                        Spacer(minLength: 8)

                        categoryChip(deadline.category)
                            .layoutPriority(2)
                    }

                    Text("DDL")
                        .font(AppTypography.text(.subheadline, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Close details")
            }

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                detailValue(
                    formattedDateTime(deadline.dueDate),
                    accessibilityLabel: "Due date \(formattedDateTime(deadline.dueDate))"
                )
                if deadline.repeatRule.isRepeating {
                    detailRow("Repeat", value: repeatSummary)
                }
                if let reminderSummary = reminderSummary(for: deadline) {
                    detailRow("Reminder", value: reminderSummary)
                }

                Button {
                    store.toggleDeadlineCompletion(deadline)
                } label: {
                    Label(
                        deadline.isCompleted ? "Mark incomplete" : "Mark complete",
                        systemImage: deadline.isCompleted ? "checkmark.square.fill" : "square"
                    )
                }
                .buttonStyle(.bordered)
            }

            if !trimmedNote(deadline).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Note")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)

                    Text(trimmedNote(deadline))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .padding()
        .frame(maxWidth: 620, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func categoryChip(_ category: DeadlineCategory) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(categoryColor(category.colorName))
                .frame(width: 7, height: 7)

            Text(category.displayName)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(AppTypography.text(.caption, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(.quaternary.opacity(0.6), in: Capsule())
        .accessibilityLabel("Category \(category.displayName)")
    }

    private func categoryColor(_ colorName: String) -> Color {
        CategoryColor.color(for: colorName)
    }

    private func detailRow(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AppTypography.text(.caption))
                .foregroundStyle(.secondary)

            Text(value)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func detailValue(_ value: String, accessibilityLabel: String) -> some View {
        Text(value)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(accessibilityLabel)
    }

    private func formattedDateTime(_ date: Date) -> String {
        let datePart = shouldShowYear(for: date)
            ? date.formatted(.dateTime.month(.abbreviated).day().year())
            : date.formatted(.dateTime.month(.abbreviated).day())
        let timePart = DateFormatting.clockTime24Hour(date)
        return "\(datePart), \(timePart)"
    }

    private func reminderSummary(for deadline: DeadlineItem) -> String? {
        DeadlineReminderDisplay.detailSummary(
            for: deadline,
            displayedOccurrenceDueDate: deadline.dueDate
        )
    }

    private func shouldShowYear(for date: Date) -> Bool {
        Calendar.current.component(.year, from: date)
            != Calendar.current.component(.year, from: Date())
    }

    private func trimmedNote(_ deadline: DeadlineItem) -> String {
        deadline.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var currentDeadline: DeadlineItem? {
        guard var currentDeadline = store.deadline(id: deadline.id) else {
            return nil
        }

        currentDeadline.dueDate = deadline.dueDate
        currentDeadline.isCompleted = currentDeadline.repeatRule.isRepeating
            ? currentDeadline.isOccurrenceCompleted(dueAt: deadline.dueDate)
            : currentDeadline.isCompleted
        return currentDeadline
    }

    private var isRepeatingDeadline: Bool {
        store.deadline(id: deadline.id)?.repeatRule.isRepeating ?? false
    }

    private var repeatSummary: String {
        store.deadline(id: deadline.id)?.repeatSummary() ?? deadline.repeatSummary()
    }

    private var deleteDialogTitle: String {
        isRepeatingDeadline
            ? "Delete Repeating Deadline"
            : "Delete this DDL?"
    }
}
