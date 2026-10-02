import SwiftUI

struct DueBoardView: View {
    @ObservedObject var store: CalendarStore
    @State private var activeSheet: DueBoardSheet?

    private let calendar = Calendar.current

    var body: some View {
        let _ = BodyEvaluationCounter.tick("DueBoardView")
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Due")
                    .font(AppTypography.text(.title2, weight: .semibold))

                Spacer()

                Text(windowSummary)
                    .font(AppTypography.text(.caption, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                if dueEntries.isEmpty {
                    ContentUnavailableView(
                        "Nothing due soon",
                        systemImage: "checklist.checked",
                        description: Text("Incomplete DDL due in the next seven days will appear here.")
                    )
                    .padding(.vertical, 28)
                } else {
                    ForEach(dueEntries) { entry in
                        DueBoardRowView(
                            deadline: entry.deadline,
                            isOverdue: entry.isOverdue,
                            referenceDate: todayStart,
                            onToggleCompletion: {
                                store.toggleDeadlineCompletion(entry.deadline)
                            },
                            onOpen: {
                                activeSheet = .detail(entry.deadline)
                            }
                        )

                        if entry.id != dueEntries.last?.id {
                            Divider()
                                .padding(.leading, 38)
                        }
                    }
                }
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.quaternary, lineWidth: 1)
            }
        }
        .sheet(item: $activeSheet) { sheet in
            NavigationStack {
                switch sheet {
                case let .detail(deadline):
                    DeadlineDetailView(
                        store: store,
                        deadline: deadline,
                        onEdit: {
                            activeSheet = .edit(deadline)
                        }
                    )
                case let .edit(deadline):
                    EditDeadlineView(
                        store: store,
                        deadline: deadline,
                        occurrenceDueDate: deadline.dueDate
                    )
                }
            }
        }
    }

    private var dueEntries: [DueBoardEntry] {
        let upcoming = store.deadlineOccurrences(
            in: DateInterval(start: todayStart, end: sevenDayEnd),
            calendar: calendar
        )
        .map(\.displayDeadline)
        .filter { !$0.isCompleted }

        let recentOverdue = store.deadlineOccurrences(
            in: DateInterval(start: overdueLookbackStart, end: todayStart),
            calendar: calendar
        )
        .map(\.displayDeadline)
        .filter { !$0.isCompleted }

        let olderOneTimeOverdue = store.deadlines.filter { deadline in
            deadline.repeatRule == .none
                && !deadline.isCompleted
                && deadline.dueDate < overdueLookbackStart
        }

        let latestOverdueByDeadline = Dictionary(grouping: recentOverdue + olderOneTimeOverdue, by: \.id)
            .compactMap { _, deadlines in
                deadlines.max { $0.dueDate < $1.dueDate }
            }

        return (latestOverdueByDeadline + upcoming)
            .map { deadline in
                DueBoardEntry(
                    deadline: deadline,
                    isOverdue: deadline.dueDate < todayStart
                )
            }
            .sorted { lhs, rhs in
                if lhs.isOverdue != rhs.isOverdue {
                    return lhs.isOverdue
                }

                if lhs.deadline.dueDate == rhs.deadline.dueDate {
                    return lhs.deadline.title.localizedCaseInsensitiveCompare(rhs.deadline.title) == .orderedAscending
                }

                return lhs.deadline.dueDate < rhs.deadline.dueDate
            }
    }

    private var todayStart: Date {
        calendar.startOfDay(for: Date())
    }

    private var sevenDayEnd: Date {
        calendar.date(byAdding: .day, value: 7, to: todayStart) ?? todayStart
    }

    private var overdueLookbackStart: Date {
        calendar.date(byAdding: .year, value: -1, to: todayStart) ?? todayStart
    }

    private var windowSummary: String {
        let end = calendar.date(byAdding: .day, value: 6, to: todayStart) ?? todayStart
        return "\(todayStart.formatted(.dateTime.month(.abbreviated).day())) - \(end.formatted(.dateTime.month(.abbreviated).day()))"
    }
}

private struct DueBoardEntry: Identifiable {
    var deadline: DeadlineItem
    var isOverdue: Bool

    var id: String {
        "\(deadline.id.uuidString)-\(deadline.dueDate.timeIntervalSinceReferenceDate)"
    }
}

private enum DueBoardSheet: Identifiable {
    case detail(DeadlineItem)
    case edit(DeadlineItem)

    var id: String {
        switch self {
        case let .detail(deadline):
            "detail-\(deadline.id.uuidString)-\(deadline.dueDate.timeIntervalSinceReferenceDate)"
        case let .edit(deadline):
            "edit-\(deadline.id.uuidString)-\(deadline.dueDate.timeIntervalSinceReferenceDate)"
        }
    }
}
