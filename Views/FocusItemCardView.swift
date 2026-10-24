import SwiftUI

struct FocusItemCardView: View {
    let item: PersistedFocusItem
    var linkedDisplayMetadata: LinkedTaskDisplayMetadata?
    var onStart: () -> Void
    var onOpenDetail: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button {
                onOpenDetail()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: primarySymbolName)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(primaryColor)
                        .frame(width: 34, height: 34)
                        .background(
                            Circle()
                                .fill(primaryColor.opacity(0.12))
                        )

                    VStack(alignment: .leading, spacing: 7) {
                        Text(CategoryNameFormatting.title(item.title, categoryName: item.categoryName))
                            .font(AppTypography.text(.headline))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        HStack(spacing: 7) {
                            modeBadge

                            if let linkedDisplayMetadata {
                                linkedBadge(for: linkedDisplayMetadata)
                            } else if let linkedKind = item.linkedItemSelection?.kind {
                                linkedBadge(for: linkedKind)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button("Start") {
                onStart()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .fixedSize()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 14)
        .frame(minHeight: 78)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
        .contentShape(Rectangle())
    }

    private var modeBadge: some View {
        Text(modeSummary)
            .font(AppTypography.text(.caption, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.secondary.opacity(0.12))
            )
    }

    private var modeSummary: String {
        switch item.focusMode {
        case .stopwatch:
            return "Stopwatch"
        case .countdown:
            let duration = DateFormatting.formatDurationShort(item.countdownDurationSeconds ?? 0)
            return "Countdown · \(duration)"
        }
    }

    private func linkedBadge(for kind: LinkedTimeBlockItemKind) -> some View {
        Label(kind.linkDisplayLabel, systemImage: "link")
            .font(AppTypography.text(.caption2, weight: .semibold))
            .foregroundStyle(linkedTintColor(for: kind))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(linkedTintColor(for: kind).opacity(0.12))
            )
    }

    private func linkedBadge(for metadata: LinkedTaskDisplayMetadata) -> some View {
        Label(metadata.kindLabel, systemImage: metadata.symbolName)
            .font(AppTypography.text(.caption2, weight: .semibold))
            .foregroundStyle(metadata.tintColor)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(metadata.tintColor.opacity(0.12))
            )
    }

    private func linkedTintColor(for kind: LinkedTimeBlockItemKind) -> Color {
        switch kind {
        case .due:
            return .orange
        case .project:
            return .blue
        case .flower:
            return .pink
        case .growth:
            return .green
        }
    }

    private var primarySymbolName: String {
        (linkedDisplayMetadata?.isProject == true ? linkedDisplayMetadata?.projectPrimarySymbolName : nil)
            ?? item.categorySymbolName
    }

    private var primaryColor: Color {
        (linkedDisplayMetadata?.isProject == true ? linkedDisplayMetadata?.projectPrimaryTintColor : nil)
            ?? color(for: item.categoryColorName)
    }

    private func color(for colorName: String) -> Color {
        CategoryColor.color(for: colorName)
    }
}

extension PersistedFocusItem {
    var focusMode: FocusTimerMode {
        FocusTimerMode(rawValue: timerModeRawValue) ?? .stopwatch
    }

    var lifeCategorySnapshot: LifeCategory {
        LifeCategory(
            id: UUID(uuidString: idValue) ?? UUID(),
            name: categoryName,
            symbolName: categorySymbolName,
            colorName: categoryColorName,
            sortOrder: Int(sortOrder)
        )
    }

    var linkedItemSelection: LinkedTimeBlockItemSelection? {
        LinkedTimeBlockItemSelection(
            kindRawValue: linkedTaskKindRaw,
            id: linkedTaskId,
            titleSnapshot: linkedTaskTitleSnapshot,
            categoryNameSnapshot: linkedTaskCategoryNameSnapshot,
            dateSnapshot: linkedTaskDateSnapshot,
            deadlineOccurrenceDueDate: linkedDeadlineOccurrenceDueDate
        )
    }
}
