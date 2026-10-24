import SwiftData
import SwiftUI

struct LinkedTaskDisplayMetadata {
    var title: String
    var kindLabel: String
    var symbolName: String
    var tintColor: Color
    var isProject: Bool
    var projectPrimarySymbolName: String?
    var projectPrimaryTintColor: Color?
    var projectPrimaryTintRGB: RGBColor?
}

enum LinkedTaskDisplayResolver {
    static func metadata(
        for selection: LinkedTimeBlockItemSelection,
        personalTaskItems: [PersistedPersonalTaskItem],
        lifeCategories: [LifeCategory] = [],
        fallbackCategory: LifeCategory? = nil
    ) -> LinkedTaskDisplayMetadata {
        metadata(
            kind: selection.kind,
            id: selection.id,
            titleSnapshot: selection.title,
            categoryNameSnapshot: selection.categoryName,
            personalTaskItems: personalTaskItems,
            lifeCategories: lifeCategories,
            fallbackCategory: fallbackCategory
        ) ?? LinkedTaskDisplayMetadata(
            title: selection.title,
            kindLabel: selection.kind.linkDisplayLabel,
            symbolName: selection.kind.linkFallbackSymbolName,
            tintColor: selection.kind.linkFallbackTintColor,
            isProject: false,
            projectPrimarySymbolName: nil,
            projectPrimaryTintColor: nil,
            projectPrimaryTintRGB: nil
        )
    }

    static func metadata(
        kind: LinkedTimeBlockItemKind?,
        id: String?,
        titleSnapshot: String?,
        categoryNameSnapshot: String?,
        personalTaskItems: [PersistedPersonalTaskItem],
        lifeCategories: [LifeCategory] = [],
        fallbackCategory: LifeCategory? = nil
    ) -> LinkedTaskDisplayMetadata? {
        guard let kind else {
            return nil
        }

        let personalTask = personalTaskItem(for: kind, id: id, in: personalTaskItems)
        let liveProject = projectItem(for: kind, id: id, in: personalTaskItems)
        let category = category(named: categoryNameSnapshot ?? personalTask?.categoryName, in: lifeCategories)
        let title = nonEmpty(titleSnapshot) ?? nonEmpty(personalTask?.title) ?? kind.linkDisplayLabel

        return LinkedTaskDisplayMetadata(
            title: title,
            kindLabel: kind.linkDisplayLabel,
            symbolName: symbolName(
                for: kind,
                personalTask: personalTask,
                category: category,
                fallbackCategory: fallbackCategory
            ),
            tintColor: tintColor(
                for: kind,
                personalTask: personalTask,
                category: category,
                fallbackCategory: fallbackCategory
            ),
            isProject: liveProject != nil,
            projectPrimarySymbolName: projectPrimarySymbolName(for: liveProject),
            projectPrimaryTintColor: projectPrimaryTintColor(for: liveProject),
            projectPrimaryTintRGB: projectPrimaryTintRGB(for: liveProject)
        )
    }

    private static func personalTaskItem(
        for kind: LinkedTimeBlockItemKind,
        id: String?,
        in items: [PersistedPersonalTaskItem]
    ) -> PersistedPersonalTaskItem? {
        guard let personalKind = kind.personalTaskKind,
              let id = nonEmpty(id)
        else {
            return nil
        }

        return items.first {
            $0.idValue == id
                && $0.kindRawValue == personalKind.rawValue
                && !$0.isArchived
        }
    }

    private static func projectItem(
        for kind: LinkedTimeBlockItemKind,
        id: String?,
        in items: [PersistedPersonalTaskItem]
    ) -> PersistedPersonalTaskItem? {
        guard kind == .project,
              let id = nonEmpty(id)
        else {
            return nil
        }

        return items.first {
            $0.idValue == id
                && $0.kindRawValue == PersonalTaskKind.project.rawValue
                && !$0.isArchived
        }
    }

    private static func symbolName(
        for kind: LinkedTimeBlockItemKind,
        personalTask: PersistedPersonalTaskItem?,
        category: LifeCategory?,
        fallbackCategory: LifeCategory?
    ) -> String {
        if let personalTask {
            return nonEmpty(personalTask.symbolName) ?? kind.linkFallbackSymbolName
        }

        return category?.symbolName
            ?? fallbackCategory?.symbolName
            ?? kind.linkFallbackSymbolName
    }

    private static func tintColor(
        for kind: LinkedTimeBlockItemKind,
        personalTask: PersistedPersonalTaskItem?,
        category: LifeCategory?,
        fallbackCategory: LifeCategory?
    ) -> Color {
        if let colorHex = nonEmpty(personalTask?.colorHex) {
            return PersonalTaskProjectStyle.color(for: colorHex)
        }

        if personalTask != nil {
            return kind.linkFallbackTintColor
        }

        if let category {
            return CategoryColor.color(for: category.colorName)
        }

        if let fallbackCategory {
            return CategoryColor.color(for: fallbackCategory.colorName)
        }

        return kind.linkFallbackTintColor
    }

    private static func projectPrimarySymbolName(for project: PersistedPersonalTaskItem?) -> String? {
        guard let project else {
            return nil
        }

        return nonEmpty(project.symbolName)
    }

    private static func projectPrimaryTintColor(for project: PersistedPersonalTaskItem?) -> Color? {
        guard let project,
              let colorHex = nonEmpty(project.colorHex),
              isValidHexColor(colorHex)
        else {
            return nil
        }

        return PersonalTaskProjectStyle.color(for: colorHex)
    }

    private static func projectPrimaryTintRGB(for project: PersistedPersonalTaskItem?) -> RGBColor? {
        guard let project,
              let colorHex = nonEmpty(project.colorHex),
              isValidHexColor(colorHex)
        else {
            return nil
        }

        let normalized = colorHex.hasPrefix("#") ? colorHex : "#\(colorHex)"
        return RGBColor(hex: normalized)
    }

    private static func isValidHexColor(_ value: String) -> Bool {
        let normalized = value.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        return normalized.count == 6 && Int(normalized, radix: 16) != nil
    }

    private static func category(named name: String?, in categories: [LifeCategory]) -> LifeCategory? {
        guard let trimmedName = nonEmpty(name) else {
            return nil
        }

        if let exact = categories.first(where: {
            $0.name.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame
        }) {
            return exact
        }

        let leafName = trimmedName
            .split(separator: "/")
            .last
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

        guard let leafName, !leafName.isEmpty else {
            return nil
        }

        return categories.first {
            $0.name.localizedCaseInsensitiveCompare(leafName) == .orderedSame
        }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct LinkTaskProjectChooserView: View {
    let store: CalendarStore
    var title: String = "Link to a task or project"
    var dismissesAfterSelection: Bool = true
    var onSelect: (LinkedTimeBlockItemSelection) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var personalTaskItems: [PersistedPersonalTaskItem]
    @Query(sort: \PersistedPersonalTaskProgressEntry.createdAt, order: .reverse)
    private var progressEntries: [PersistedPersonalTaskProgressEntry]
    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var lifeCategories: [PersistedLifeCategory]

    @State private var selectedKind: LinkedTimeBlockItemKind = .due

    private let calendar = Calendar.current

    var body: some View {
        let _ = store.timeContext // re-render on day rollover and time-zone changes
        VStack(alignment: .leading, spacing: 16) {
            header

            Picker("Link type", selection: $selectedKind) {
                ForEach(LinkedTimeBlockItemKind.allCases) { kind in
                    Text(kind.chooserTitle).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(selections(for: selectedKind), id: \.listIdentity) { selection in
                        selectionRow(selection)
                    }

                    if selections(for: selectedKind).isEmpty {
                        ContentUnavailableView(
                            selectedKind.emptyTitle,
                            systemImage: selectedKind.symbolName
                        )
                        .padding(.vertical, 44)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(20)
        .frame(minWidth: 340, minHeight: 420)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(AppTypography.text(.title3, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("Cancel") {
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func selectionRow(_ selection: LinkedTimeBlockItemSelection) -> some View {
        let metadata = LinkedTaskDisplayResolver.metadata(
            for: selection,
            personalTaskItems: personalTaskItems,
            lifeCategories: activeLifeCategorySnapshots
        )

        return Button {
            onSelect(selection)
            if dismissesAfterSelection {
                dismiss()
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: metadata.symbolName)
                    .font(.headline)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(metadata.tintColor)
                    .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 4) {
                    Text(selection.title)
                        .font(AppTypography.text(.subheadline, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let subtitle = selection.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(AppTypography.text(.caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .padding(12)
            .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(.quaternary, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func selections(for kind: LinkedTimeBlockItemKind) -> [LinkedTimeBlockItemSelection] {
        switch kind {
        case .due:
            dueSelections
        case .project, .flower, .growth:
            personalTaskSelections(for: kind)
        }
    }

    private var dueSelections: [LinkedTimeBlockItemSelection] {
        let todayStart = calendar.startOfDay(for: Date())
        let lookbackStart = calendar.date(byAdding: .day, value: -30, to: todayStart) ?? todayStart
        let upcomingEnd = calendar.date(byAdding: .day, value: 60, to: todayStart) ?? todayStart

        return store.deadlineOccurrences(
            in: DateInterval(start: lookbackStart, end: upcomingEnd),
            calendar: calendar
        )
        .filter { !$0.isCompleted }
        .map { occurrence in
            let deadline = occurrence.displayDeadline

            return LinkedTimeBlockItemSelection(
                kind: .due,
                id: deadline.id.uuidString,
                title: deadline.title,
                subtitle: dueSubtitle(for: deadline),
                categoryName: deadline.category.name,
                date: deadline.dueDate,
                deadlineOccurrenceDueDate: occurrence.occurrenceDueDate
            )
        }
    }

    private func personalTaskSelections(
        for kind: LinkedTimeBlockItemKind
    ) -> [LinkedTimeBlockItemSelection] {
        guard let personalKind = kind.personalTaskKind else {
            return []
        }

        return personalTaskItems
            .filter { item in
                item.kindRawValue == personalKind.rawValue
                    && !item.isArchived
                    && !item.isCompleted
            }
            .sorted { lhs, rhs in
                if lhs.sortOrder == rhs.sortOrder {
                    return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
                }

                return lhs.sortOrder < rhs.sortOrder
            }
            .map { item in
                let categoryName = suggestedCategoryName(for: kind)

                return LinkedTimeBlockItemSelection(
                    kind: kind,
                    id: item.idValue,
                    title: item.title,
                    subtitle: personalTaskSubtitle(for: item, kind: kind, categoryName: categoryName),
                    categoryName: categoryName,
                    date: item.targetDate,
                    deadlineOccurrenceDueDate: nil
                )
            }
    }

    private func dueSubtitle(for deadline: DeadlineItem) -> String {
        [
            deadline.category.displayName,
            dueDateLabel(for: deadline.dueDate),
        ]
        .joined(separator: " · ")
    }

    private func personalTaskSubtitle(
        for item: PersistedPersonalTaskItem,
        kind: LinkedTimeBlockItemKind,
        categoryName: String?
    ) -> String? {
        var parts: [String] = []

        if let categoryName {
            parts.append(CategoryNameFormatting.displayName(categoryName))
        }

        if let targetDate = item.targetDate {
            parts.append("Target \(compactDate(targetDate))")
        } else if kind == .project, let latestProgress = latestProgress(for: item) {
            parts.append("Latest \(compactDate(latestProgress.createdAt))")
        }

        let note = item.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if parts.isEmpty, !note.isEmpty {
            parts.append(note)
        }

        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func latestProgress(for item: PersistedPersonalTaskItem) -> PersistedPersonalTaskProgressEntry? {
        progressEntries.first { $0.parentTaskIdValue == item.idValue }
    }

    private func suggestedCategoryName(for kind: LinkedTimeBlockItemKind) -> String? {
        switch kind {
        case .due:
            nil
        case .project:
            categoryPath(named: "Projects", preferredParentName: "Build")
        case .flower:
            categoryPath(named: "Flowers", preferredParentName: "Build")
        case .growth:
            activeCategory(named: "Study")?.name
        }
    }

    private func categoryPath(named name: String, preferredParentName: String) -> String? {
        guard let category = activeCategory(named: name) else {
            return nil
        }

        guard let parentId = category.parentId,
              let parent = lifeCategories.first(where: { $0.id == parentId && !$0.isArchived }),
              parent.name.localizedCaseInsensitiveCompare(preferredParentName) == .orderedSame
        else {
            return category.name
        }

        return "\(parent.name) / \(category.name)"
    }

    private func activeCategory(named name: String) -> PersistedLifeCategory? {
        lifeCategories.first {
            !$0.isArchived && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
    }

    private var activeLifeCategorySnapshots: [LifeCategory] {
        lifeCategories
            .filter { !$0.isArchived }
            .map {
                LifeCategory(
                    id: $0.id,
                    name: $0.name,
                    symbolName: $0.symbolName,
                    colorName: $0.colorName,
                    sortOrder: $0.sortOrder
                )
            }
    }

    private func dueDateLabel(for date: Date) -> String {
        let today = calendar.startOfDay(for: Date())

        if calendar.isDate(date, inSameDayAs: today) {
            return "Due today"
        }

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Due tomorrow"
        }

        if date < today {
            return "Overdue \(compactDate(date))"
        }

        return "Due \(compactDate(date))"
    }

    private func compactDate(_ date: Date) -> String {
        let currentYear = calendar.component(.year, from: Date())
        let dateYear = calendar.component(.year, from: date)

        if currentYear == dateYear {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }

        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}

struct LinkTaskProjectPickerControl: View {
    let store: CalendarStore
    @Binding var selection: LinkedTimeBlockItemSelection?
    var usesCompactRemoveButton = false
    var onSelect: (LinkedTimeBlockItemSelection) -> Void

    @State private var isShowingChooser = false
    @Query(sort: \PersistedPersonalTaskItem.sortOrder)
    private var personalTaskItems: [PersistedPersonalTaskItem]
    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var lifeCategories: [PersistedLifeCategory]

    var body: some View {
        let metadata = selection.map {
            LinkedTaskDisplayResolver.metadata(
                for: $0,
                personalTaskItems: personalTaskItems,
                lifeCategories: activeLifeCategorySnapshots
            )
        }

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Button {
                    isShowingChooser = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: metadata?.symbolName ?? "link")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(metadata?.tintColor ?? Color.secondary)
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 3) {
                            if selection == nil {
                                Text("Link to a task or project?")
                                    .font(AppTypography.text(.subheadline, weight: .medium))
                                    .foregroundStyle(.primary)
                            } else {
                                Text("Link to a task or project?")
                                    .font(AppTypography.text(.caption))
                                    .foregroundStyle(.secondary)

                                Text(selectionSummary)
                                    .font(AppTypography.text(.subheadline, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(.quaternary, lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)

                if selection != nil {
                    if usesCompactRemoveButton {
                        Button(role: .destructive) {
                            selection = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove link")
                    } else {
                        Button("Remove link", role: .destructive) {
                            selection = nil
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingChooser) {
            LinkTaskProjectChooserView(store: store) { newSelection in
                selection = newSelection
                onSelect(newSelection)
                isShowingChooser = false
            }
        }
    }

    private var selectionSummary: String {
        guard let selection else { return "" }
        return "\(selection.title) · \(selection.kind.singleTitle)"
    }

    private var activeLifeCategorySnapshots: [LifeCategory] {
        lifeCategories
            .filter { !$0.isArchived }
            .map {
                LifeCategory(
                    id: $0.id,
                    name: $0.name,
                    symbolName: $0.symbolName,
                    colorName: $0.colorName,
                    sortOrder: $0.sortOrder
                )
            }
    }
}

private extension LinkedTimeBlockItemKind {
    var chooserTitle: String {
        switch self {
        case .due:
            "Due"
        case .project:
            "Projects"
        case .flower:
            "Flowers"
        case .growth:
            "Growth"
        }
    }

    var singleTitle: String {
        switch self {
        case .due:
            "Due"
        case .project:
            "Project"
        case .flower:
            "Flower"
        case .growth:
            "Growth"
        }
    }

    var emptyTitle: String {
        switch self {
        case .due:
            "No due tasks"
        case .project:
            "No projects"
        case .flower:
            "No flowers"
        case .growth:
            "No growth items"
        }
    }

    var symbolName: String {
        switch self {
        case .due:
            "checkmark.circle"
        case .project:
            "folder"
        case .flower:
            "camera.macro"
        case .growth:
            "leaf"
        }
    }

    var tintColor: Color {
        switch self {
        case .due:
            .orange
        case .project:
            .purple
        case .flower:
            .pink
        case .growth:
            .green
        }
    }

    var personalTaskKind: PersonalTaskKind? {
        switch self {
        case .due:
            nil
        case .project:
            .project
        case .flower:
            .flower
        case .growth:
            .growth
        }
    }

    var linkFallbackSymbolName: String {
        switch self {
        case .due:
            "checkmark.circle"
        case .project:
            PersonalTaskProjectStyle.defaultSymbolName
        case .flower:
            "camera.macro"
        case .growth:
            "leaf"
        }
    }

    var linkFallbackTintColor: Color {
        switch self {
        case .due:
            .orange
        case .project:
            PersonalTaskProjectStyle.color(for: PersonalTaskProjectStyle.defaultColorHex)
        case .flower:
            PersonalTaskProjectStyle.softFlowerPink
        case .growth:
            .green
        }
    }
}
