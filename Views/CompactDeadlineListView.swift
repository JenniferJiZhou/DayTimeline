import SwiftUI

struct CompactDeadlineListView: View {
    var deadlines: [DeadlineItem]
    var maxVisibleIncomplete = 3
    var showsMetadata = true
    var rowHeight: CGFloat?
    var layout: CompactDeadlineListLayout = .vertical
    var emphasizesOverdue = false
    var isShowingIncomplete = true
    var usesCompactDueSpacing = false
    var showsHideFinishedAction = true
    var now: Date = .now
    @Binding var isShowingAllIncomplete: Bool
    @Binding var isShowingFinished: Bool
    var onToggleCompletion: (DeadlineItem) -> Void
    var onEdit: (DeadlineItem) -> Void
    @State private var availableWidth: CGFloat = 0

    var body: some View {
        Group {
            switch layout {
            case .vertical:
                verticalContent(visibleIncompleteLimit: maxVisibleIncomplete)
            case .wrappingChips:
                wrappingContent
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        availableWidth = proxy.size.width
                    }
                    .onChange(of: proxy.size.width) { _, newWidth in
                        availableWidth = newWidth
                    }
            }
        }
    }

    private var incompleteDeadlines: [DeadlineItem] {
        sortedDeadlines.filter { !$0.isCompleted }
    }

    private var completedDeadlines: [DeadlineItem] {
        sortedDeadlines.filter(\.isCompleted)
    }

    private var wrappingVisibleIncompleteLimit: Int {
        switch layout {
        case .vertical:
            return maxVisibleIncomplete
        case let .wrappingChips(estimatedItemWidth, visibleRows):
            let itemWidth = max(estimatedItemWidth, 1)
            let itemsPerRow = max(Int(availableWidth / itemWidth), 1)
            return max(itemsPerRow * visibleRows, 1)
        }
    }

    private var wrappingColumns: [GridItem] {
        switch layout {
        case .vertical:
            return []
        case let .wrappingChips(estimatedItemWidth, _):
            return [
                GridItem(
                    .adaptive(minimum: estimatedItemWidth, maximum: estimatedItemWidth * 1.8),
                    spacing: usesCompactDueSpacing ? 5 : 8,
                    alignment: .leading
                )
            ]
        }
    }

    private func visibleIncompleteDeadlines(limit: Int) -> [DeadlineItem] {
        guard isShowingIncomplete else {
            return []
        }

        if isShowingAllIncomplete {
            return incompleteDeadlines
        }

        return Array(incompleteDeadlines.prefix(limit))
    }

    private func hiddenIncompleteCount(limit: Int) -> Int {
        guard isShowingIncomplete, !isShowingAllIncomplete else {
            return 0
        }

        return max(0, incompleteDeadlines.count - limit)
    }

    private var finishedToggleTitle: String {
        if isShowingFinished {
            return "Finished tasks"
        }

        return "Finished tasks \(completedDeadlines.count)"
    }

    private var sortedDeadlines: [DeadlineItem] {
        deadlines.sorted {
            let lhsIsActiveOverdue = isActiveOverdue($0)
            let rhsIsActiveOverdue = isActiveOverdue($1)
            if lhsIsActiveOverdue != rhsIsActiveOverdue {
                return lhsIsActiveOverdue
            }

            if $0.isCompleted != $1.isCompleted {
                return !$0.isCompleted
            }

            if $0.dueDate != $1.dueDate {
                return $0.dueDate < $1.dueDate
            }

            return $0.createdAt < $1.createdAt
        }
    }

    private func verticalContent(visibleIncompleteLimit: Int) -> some View {
        VStack(alignment: .leading, spacing: usesCompactDueSpacing ? 1 : 3) {
            ForEach(visibleIncompleteDeadlines(limit: visibleIncompleteLimit)) { deadline in
                deadlineRow(deadline)
            }

            expansionControls(visibleIncompleteLimit: visibleIncompleteLimit)
        }
    }

    private var wrappingContent: some View {
        VStack(alignment: .leading, spacing: usesCompactDueSpacing ? 2 : 6) {
            LazyVGrid(columns: wrappingColumns, alignment: .leading, spacing: usesCompactDueSpacing ? 2 : 4) {
                ForEach(visibleIncompleteDeadlines(limit: wrappingVisibleIncompleteLimit)) { deadline in
                    deadlineRow(deadline)
                }
            }

            expansionControls(visibleIncompleteLimit: wrappingVisibleIncompleteLimit)
        }
    }

    @ViewBuilder
    private func expansionControls(visibleIncompleteLimit: Int) -> some View {
        let hiddenCount = hiddenIncompleteCount(limit: visibleIncompleteLimit)

        if isShowingIncomplete, hiddenCount > 0 {
            compactActionButton("+\(hiddenCount) more") {
                isShowingAllIncomplete = true
            }
        } else if isShowingIncomplete,
                  isShowingAllIncomplete,
                  incompleteDeadlines.count > visibleIncompleteLimit {
            compactActionButton("Show less") {
                isShowingAllIncomplete = false
            }
        }

        if isShowingIncomplete, !completedDeadlines.isEmpty {
            compactActionButton(finishedToggleTitle) {
                isShowingFinished.toggle()
            }

            if isShowingFinished {
                switch layout {
                case .vertical:
                    ForEach(completedDeadlines) { deadline in
                        deadlineRow(deadline)
                    }
                case .wrappingChips:
                    LazyVGrid(columns: wrappingColumns, alignment: .leading, spacing: usesCompactDueSpacing ? 2 : 4) {
                        ForEach(completedDeadlines) { deadline in
                            deadlineRow(deadline)
                        }
                    }
                }

                if showsHideFinishedAction {
                    compactActionButton("Hide finished") {
                        isShowingFinished = false
                    }
                }
            }
        }
    }

    private func deadlineRow(_ deadline: DeadlineItem) -> some View {
        let isActiveOverdue = isActiveOverdue(deadline)

        return HStack(alignment: .firstTextBaseline, spacing: showsMetadata ? 9 : 4) {
            Button {
                onToggleCompletion(deadline)
            } label: {
                Image(
                    systemName: deadline.isCompleted
                        ? "checkmark.square.fill"
                        : "square"
                )
                .font(showsMetadata ? AppTypography.text(.body) : AppTypography.text(.caption2))
                .foregroundStyle(
                    deadline.isCompleted
                        ? Color.accentColor
                        : isActiveOverdue ? Color.red : Color.secondary
                )
                .frame(width: showsMetadata ? 18 : 14, height: showsMetadata ? 18 : 14)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                deadline.isCompleted
                    ? "Mark \(deadline.title) incomplete"
                    : "Mark \(deadline.title) complete"
            )

            if showsMetadata {
                Circle()
                    .fill(isActiveOverdue ? Color.red : categoryColor(deadline.category))
                    .frame(width: 7, height: 7)
            }

            Button {
                onEdit(deadline)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 3) {
                        Text(deadline.title)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if isActiveOverdue && !showsMetadata {
                            Text("· \(overdueDateTitle(for: deadline))")
                                .lineLimit(1)
                                .layoutPriority(1)
                        }
                    }
                    .font(showsMetadata
                        ? AppTypography.text(.subheadline, weight: .medium)
                        : AppTypography.text(.caption2, weight: .medium))
                    .foregroundStyle(
                        deadline.isCompleted
                            ? .secondary
                            : isActiveOverdue ? Color.red : Color.primary
                    )
                    .strikethrough(deadline.isCompleted)

                    if showsMetadata {
                        HStack(spacing: 6) {
                            Text(deadline.category.displayName)
                            Text(DateFormatting.clockTime24Hour(deadline.dueDate))
                                .font(AppTypography.number(.caption))
                                .monospacedDigit()
                        }
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View details for \(deadline.title)")
        }
        .frame(height: rowHeight, alignment: .leading)
        .background {
            if isActiveOverdue {
                Capsule()
                    .fill(Color.red.opacity(0.08))
            }
        }
    }

    private func compactActionButton(
        _ title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(showsMetadata
                    ? AppTypography.text(.caption, weight: .medium)
                    : AppTypography.text(.caption2, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(height: compactActionRowHeight, alignment: .leading)
    }

    private func categoryColor(_ category: DeadlineCategory) -> Color {
        CategoryColor.color(for: category.colorName)
    }

    private func isActiveOverdue(_ deadline: DeadlineItem) -> Bool {
        emphasizesOverdue && !deadline.isCompleted && deadline.dueDate < now
    }

    private func overdueDateTitle(for deadline: DeadlineItem) -> String {
        deadline.dueDate.formatted(.dateTime.month(.abbreviated).day())
    }

    private var compactActionRowHeight: CGFloat? {
        guard usesCompactDueSpacing, let rowHeight else {
            return rowHeight
        }

        return max(rowHeight - 2, 14)
    }
}

enum CompactDeadlineListLayout {
    case vertical
    case wrappingChips(estimatedItemWidth: CGFloat = 150, visibleRows: Int = 3)
}
