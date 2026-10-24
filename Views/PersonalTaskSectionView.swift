import SwiftData
import SwiftUI

struct PersonalTaskSectionView: View {
    var kind: PersonalTaskKind
    var fallbackCategories: [LifeCategory]

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var allItems: [PersistedPersonalTaskItem]
    @Query(sort: \PersistedPersonalTaskProgressEntry.createdAt, order: .reverse)
    private var progressEntries: [PersistedPersonalTaskProgressEntry]

    @State private var isShowingAddItem = false
    @State private var isShowingArchivedItems = false
    @State private var selectedTask: PersonalTaskSelection?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Label(kind.displayName, systemImage: kind.symbolName)
                    .font(AppTypography.text(.title3, weight: .semibold))
                    .foregroundStyle(kindTint)

                Spacer()

                Button {
                    isShowingAddItem = true
                } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Add \(kind.displayName)")
            }

            if sectionItems.isEmpty {
                Text(kind.emptyTitle)
                    .font(AppTypography.text(.callout))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(sectionItems, id: \.idValue) { item in
                        personalTaskRow(item)

                        if item.idValue != sectionItems.last?.idValue {
                            Divider()
                                .padding(.leading, 30)
                        }
                    }
                }
            }

            if !archivedItems.isEmpty {
                archivedSection
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.quaternary, lineWidth: 1)
        }
        .sheet(isPresented: $isShowingAddItem) {
            NavigationStack {
                PersonalTaskAddView(
                    kind: kind,
                    fallbackCategories: fallbackCategories,
                    onCancel: {
                        isShowingAddItem = false
                    },
                    onSave: { title, note, targetDate, categoryName, colorHex, symbolName in
                        addItem(
                            title: title,
                            note: note,
                            targetDate: targetDate,
                            categoryName: categoryName,
                            colorHex: colorHex,
                            symbolName: symbolName
                        )
                    }
                )
            }
        }
        .sheet(item: $selectedTask) { selection in
            NavigationStack {
                if let item = allItems.first(where: { $0.idValue == selection.id }) {
                    PersonalTaskDetailView(
                        item: item,
                        fallbackCategories: fallbackCategories
                    )
                } else {
                    ContentUnavailableView(
                        "Item Not Found",
                        systemImage: "checklist.unchecked",
                        description: Text("This item may have already been removed.")
                    )
                }
            }
            }
    }

    private var sectionItems: [PersistedPersonalTaskItem] {
        allItems
            .filter { item in
                item.kindRawValue == kind.rawValue
                    && !item.isArchived
                    && !item.isCompleted
            }
            .sorted { lhs, rhs in
                if lhs.sortOrder == rhs.sortOrder {
                    return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
                }

                return lhs.sortOrder < rhs.sortOrder
            }
    }

    private var archivedItems: [PersistedPersonalTaskItem] {
        allItems
            .filter { item in
                item.kindRawValue == kind.rawValue
                    && item.isArchived
                    && !item.isCompleted
            }
            .sorted { lhs, rhs in
                if lhs.sortOrder == rhs.sortOrder {
                    return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
                }

                return lhs.sortOrder < rhs.sortOrder
            }
    }

    private var archivedSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.18)) {
                    isShowingArchivedItems.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isShowingArchivedItems ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.bold))

                    Text("Archived")
                        .font(AppTypography.text(.caption, weight: .semibold))

                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding(.top, 0)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isShowingArchivedItems {
                VStack(spacing: 0) {
                    ForEach(archivedItems, id: \.idValue) { item in
                        personalTaskRow(item, isArchived: true)

                        if item.idValue != archivedItems.last?.idValue {
                            Divider()
                                .padding(.leading, 30)
                        }
                    }
                }
            }
        }
    }

    private func personalTaskRow(
        _ item: PersistedPersonalTaskItem,
        isArchived: Bool = false
    ) -> some View {
        Button {
            selectedTask = PersonalTaskSelection(id: item.idValue)
        } label: {
            HStack(alignment: .top, spacing: 9) {
                if kind == .project {
                    Image(systemName: item.projectSymbolName)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(PersonalTaskProjectStyle.color(for: item.projectColorHex))
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(PersonalTaskProjectStyle.color(for: item.projectColorHex).opacity(isArchived ? 0.08 : 0.14))
                        )
                        .opacity(isArchived ? 0.65 : 1)
                } else if isArchived {
                    Image(systemName: "archivebox")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 24, alignment: .trailing)
                } else {
                    Text("\(rowNumber(for: item)).")
                        .font(AppTypography.text(.subheadline, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .trailing)
                }

                VStack(alignment: .leading, spacing: 2) {
                    if kind == .growth, let targetDate = item.targetDate {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(item.title)
                                .font(AppTypography.text(.body, weight: .medium))
                                .foregroundStyle(isArchived ? .secondary : .primary)
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Text("by \(compactDate(targetDate))")
                                .font(AppTypography.text(.callout, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(item.title)
                            .font(AppTypography.text(.body, weight: .medium))
                            .foregroundStyle(isArchived ? .secondary : .primary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let subtitle = subtitle(for: item) {
                        Text(subtitle)
                            .font(AppTypography.text(.callout))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .contentShape(Rectangle())
            .padding(.vertical, isArchived ? 5 : 6)
        }
        .buttonStyle(.plain)
    }

    private func rowNumber(for item: PersistedPersonalTaskItem) -> Int {
        (sectionItems.firstIndex { $0.idValue == item.idValue } ?? 0) + 1
    }

    private func subtitle(for item: PersistedPersonalTaskItem) -> String? {
        if kind == .project {
            guard let latestProgress = latestProgress(for: item) else {
                return "No progress yet"
            }

            return "\(formattedDate(latestProgress.createdAt)) · \(latestProgress.text)"
        }

        if kind == .lookingForward, let targetDate = item.targetDate {
            return formattedDate(targetDate)
        }

        if kind == .growth {
            if let categoryName = item.categoryName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !categoryName.isEmpty {
                return CategoryNameFormatting.displayName(categoryName)
            }
        }

        let note = item.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return note.isEmpty ? nil : note
    }

    private func latestProgress(for item: PersistedPersonalTaskItem) -> PersistedPersonalTaskProgressEntry? {
        progressEntries.first { $0.parentTaskIdValue == item.idValue }
    }

    private func formattedDate(_ date: Date) -> String {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        let dateYear = calendar.component(.year, from: date)

        if currentYear == dateYear {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }

        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private func compactDate(_ date: Date) -> String {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let currentYear = calendar.component(.year, from: Date())
        let year = components.year ?? currentYear
        let month = components.month ?? 1
        let day = components.day ?? 1

        if year == currentYear {
            return "\(month)/\(day)"
        }

        return "\(year)/\(month)/\(day)"
    }

    private func addItem(
        title: String,
        note: String,
        targetDate: Date?,
        categoryName: String?,
        colorHex: String?,
        symbolName: String?
    ) {
        let now = Date()
        modelContext.insert(
            PersistedPersonalTaskItem(
                kindRawValue: kind.rawValue,
                title: title,
                note: note,
                targetDate: targetDate,
                categoryName: kind == .growth ? categoryName : nil,
                colorHex: kind == .project ? colorHex : nil,
                symbolName: kind == .project ? symbolName : nil,
                createdAt: now,
                updatedAt: now,
                sortOrder: nextSortOrder()
            )
        )
        saveModelChanges()
        isShowingAddItem = false
    }

    private var kindTint: Color {
        switch kind {
        case .project:
            return .blue
        case .flower:
            return PersonalTaskProjectStyle.softFlowerPink
        case .growth:
            return .green
        case .lookingForward:
            return .purple
        }
    }
}

private struct PersonalTaskSelection: Identifiable {
    var id: String
}

enum PersonalTaskProjectStyle {
    static let defaultColorHex = "#3B82F6"
    static let defaultSymbolName = "folder.fill"
    static let softFlowerPink = Color(red: 0.96, green: 0.47, blue: 0.64)

    static let colorOptions = [
        "#3B82F6",
        "#14B8A6",
        "#22C55E",
        "#F59E0B",
        "#EF4444",
        "#A855F7",
        "#EC4899",
        "#6366F1",
        "#64748B",
    ]

    static let symbolOptions = [
        "folder.fill",
        "hammer.fill",
        "laptopcomputer",
        "doc.text.fill",
        "calendar",
        "pencil.and.outline",
        "sparkles",
        "flag.fill",
        "lightbulb.fill",
        "shippingbox.fill",
        "paintbrush.fill",
        "wand.and.stars",
        "chart.bar.fill",
        "checkmark.seal.fill",
        "paperplane.fill",
        "books.vertical.fill",
    ]

    static func color(for hex: String) -> Color {
        let normalized = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))

        guard normalized.count == 6,
              let value = Int(normalized, radix: 16)
        else {
            return .blue
        }

        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        return Color(red: red, green: green, blue: blue)
    }
}

extension PersistedPersonalTaskItem {
    var projectColorHex: String {
        let trimmed = colorHex?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? PersonalTaskProjectStyle.defaultColorHex : trimmed
    }

    var projectSymbolName: String {
        let trimmed = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? PersonalTaskProjectStyle.defaultSymbolName : trimmed
    }
}

private extension PersonalTaskSectionView {
    func nextSortOrder() -> Double {
        (allItems.map(\.sortOrder).max() ?? -1) + 1
    }

    func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save personal task item: \(error)")
        }
    }
}
