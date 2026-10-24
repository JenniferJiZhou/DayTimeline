import SwiftData
import SwiftUI

struct DeadlineCategoryPickerControl: View {
    @Binding var selectedCategory: DeadlineCategory?
    var fallbackCategories: [DeadlineCategory]

    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var persistedCategories: [PersistedLifeCategory]

    @State private var isShowingPicker = false

    var body: some View {
        Button {
            isShowingPicker = true
        } label: {
            HStack(spacing: 10) {
                if let selectedCategory {
                    Image(systemName: selectedCategory.symbolName)
                        .foregroundStyle(color(for: selectedCategory.colorName))
                        .frame(width: 22)

                    Text(selectedCategory.displayName)
                        .lineLimit(1)
                } else {
                    Image(systemName: "checklist.unchecked")
                        .foregroundStyle(.secondary)
                        .frame(width: 22)

                    Text("Choose Task Category")
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.secondary.opacity(0.10))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Task Category")
        .onAppear {
            ensureSelection()
        }
        .sheet(isPresented: $isShowingPicker) {
            DeadlineCategoryPickerSheet(
                queriedCategories: persistedCategories,
                fallbackCategories: fallbackCategories,
                selectedCategory: $selectedCategory,
                isPresented: $isShowingPicker
            )
        }
    }

    private func ensureSelection() {
        guard selectedCategory == nil else {
            return
        }

        if let firstPersistedCategory = firstTaskCategory(in: persistedCategories) {
            selectedCategory = deadlineCategory(from: firstPersistedCategory, in: persistedCategories)
        } else {
            selectedCategory = fallbackCategories.first
        }
    }

    private func firstTaskCategory(in categories: [PersistedLifeCategory]) -> PersistedLifeCategory? {
        categories
            .filter { category in
                category.isTaskCategory && !category.isArchived
            }
            .sorted(by: categorySort)
            .first
    }

    private func deadlineCategory(
        from category: PersistedLifeCategory,
        in categories: [PersistedLifeCategory]
    ) -> DeadlineCategory {
        if let parentId = category.parentId,
           let parent = categories.first(where: { $0.id == parentId }) {
            return DeadlineCategory(
                id: category.id,
                name: "\(parent.name) / \(category.name)",
                symbolName: category.symbolName,
                colorName: category.colorName,
                sortOrder: category.sortOrder,
                parentCategoryId: parentId
            )
        }

        return DeadlineCategory(
            id: category.id,
            name: category.name,
            symbolName: category.symbolName,
            colorName: category.colorName,
            sortOrder: category.sortOrder,
            parentCategoryId: nil
        )
    }

    private func categorySort(
        _ lhs: PersistedLifeCategory,
        _ rhs: PersistedLifeCategory
    ) -> Bool {
        if lhs.sortOrder == rhs.sortOrder {
            return lhs.name < rhs.name
        }

        return lhs.sortOrder < rhs.sortOrder
    }

    private func color(for colorName: String) -> Color {
        DeadlineCategoryPickerColor.color(for: colorName)
    }
}

private struct DeadlineCategoryPickerSheet: View {
    var queriedCategories: [PersistedLifeCategory]
    var fallbackCategories: [DeadlineCategory]
    @Binding var selectedCategory: DeadlineCategory?
    @Binding var isPresented: Bool

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var sheetQueriedCategories: [PersistedLifeCategory]

    @State private var manuallyFetchedCategories: [PersistedLifeCategory] = []
    @State private var expandedGroupIds: Set<UUID> = []
    @State private var isShowingManager = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !activeTopLevelCategories.isEmpty {
                        customCategoryContent
                    } else if !fallbackCategories.isEmpty {
                        fallbackContent
                    } else {
                        emptyState
                    }

                    manageCategoriesButton
                }
                .padding(18)
            }
            .navigationTitle("Choose Task Category")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        isPresented = false
                    }
                }
            }
            .onAppear {
                refreshManualCategories()
            }
            .onChange(of: isShowingManager) { _, isShowing in
                if !isShowing {
                    refreshManualCategories()
                    // The manager saves straight to the model context; tell the
                    // app so CalendarStore reloads its category copies.
                    NotificationCenter.default.post(name: .lifeCategoriesEdited, object: nil)
                }
            }
            .sheet(isPresented: $isShowingManager) {
                DeadlineCategoryManagerView()
            }
        }
    }

    private var customCategoryContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(activeTopLevelCategories, id: \.id) { category in
                categoryRow(category)

                if category.isGroup && expandedGroupIds.contains(category.id) {
                    ForEach(activeChildren(for: category), id: \.id) { child in
                        categoryRow(child)
                            .padding(.leading, 24)
                    }
                }
            }
        }
    }

    private var fallbackContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Current Category")
                .font(AppTypography.text(.caption, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ForEach(fallbackCategories) { category in
                Button {
                    selectedCategory = category
                    isPresented = false
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: category.symbolName)
                            .foregroundStyle(color(for: category.colorName))
                            .frame(width: 22)

                        Text(category.displayName)
                            .foregroundStyle(.primary)

                        Spacer()

                        if selectedCategory?.id == category.id {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .background(rowBackground)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No task categories available")
                .font(AppTypography.text(.headline))

            Text("Choose from Life Category or create a task category before assigning deadlines.")
                .font(AppTypography.text(.subheadline))
                .foregroundStyle(.secondary)

            Button {
                isShowingManager = true
            } label: {
                Label("Manage Task Categories", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowBackground)
    }

    private var manageCategoriesButton: some View {
        Button {
            isShowingManager = true
        } label: {
            HStack {
                Label("Manage Task Categories...", systemImage: "slider.horizontal.3")
                Spacer()
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background(rowBackground)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private func categoryRow(_ category: PersistedLifeCategory) -> some View {
        let children = activeChildren(for: category)
        let canExpand = category.isGroup && !children.isEmpty
        let isExpanded = expandedGroupIds.contains(category.id)

        return HStack(spacing: 10) {
            if category.isTaskCategory {
                Button {
                    selectedCategory = deadlineCategory(from: category)
                    isPresented = false
                } label: {
                    categoryLabel(category, canExpand: canExpand)
                }
                .buttonStyle(.plain)
            } else {
                categoryLabel(category, canExpand: canExpand)
                    .foregroundStyle(.secondary)
            }

            if canExpand {
                Divider()
                    .frame(height: 28)

                Button {
                    toggleExpanded(category.id)
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 38)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.secondary.opacity(0.10))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "Collapse task category group" : "Expand task category group")
                .padding(.trailing, 8)
            }
        }
        .background(rowBackground)
    }

    private func categoryLabel(
        _ category: PersistedLifeCategory,
        canExpand: Bool
    ) -> some View {
        HStack(spacing: 10) {
            categoryIcon(for: category)

            VStack(alignment: .leading, spacing: 2) {
                Text(category.name)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if !category.isTaskCategory {
                    Text("Group")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if selectedCategory?.id == category.id {
                Image(systemName: "checkmark")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 10)
        .padding(.leading, 12)
        .padding(.trailing, canExpand ? 0 : 12)
        .contentShape(Rectangle())
    }

    private var rowBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.secondary.opacity(0.08))
    }

    private var categories: [PersistedLifeCategory] {
        let combinedCategories = firstNonEmpty(
            sheetQueriedCategories,
            queriedCategories,
            manuallyFetchedCategories
        )

        return combinedCategories.sorted(by: categorySort)
    }

    private var activeTopLevelCategories: [PersistedLifeCategory] {
        categories
            .filter { category in
                !category.isArchived
                    && category.parentId == nil
                    && (category.isTaskCategory || !activeChildren(for: category).isEmpty)
            }
            .sorted(by: categorySort)
    }

    private func activeChildren(for group: PersistedLifeCategory) -> [PersistedLifeCategory] {
        guard group.isGroup && !group.isArchived else {
            return []
        }

        return categories
            .filter { category in
                !category.isArchived
                    && category.parentId == group.id
                    && category.isTaskCategory
            }
            .sorted(by: categorySort)
    }

    private func toggleExpanded(_ groupId: UUID) {
        if expandedGroupIds.contains(groupId) {
            expandedGroupIds.remove(groupId)
        } else {
            expandedGroupIds.insert(groupId)
        }
    }

    private func refreshManualCategories() {
        do {
            manuallyFetchedCategories = try modelContext
                .fetch(FetchDescriptor<PersistedLifeCategory>())
                .sorted(by: categorySort)
        } catch {
            manuallyFetchedCategories = []
        }
    }

    private func categoryIcon(for category: PersistedLifeCategory) -> some View {
        Image(systemName: category.symbolName)
            .font(category.isGroup && category.parentId == nil
                ? AppTypography.text(.body, weight: .semibold)
                : AppTypography.text(.callout))
            .foregroundStyle(color(for: category.colorName))
            .opacity(category.isTaskCategory ? 1 : 0.65)
            .frame(width: 24, height: 24)
    }

    private func deadlineCategory(from category: PersistedLifeCategory) -> DeadlineCategory {
        if let parentId = category.parentId,
           let parent = categories.first(where: { $0.id == parentId }) {
            return DeadlineCategory(
                id: category.id,
                name: "\(parent.name) / \(category.name)",
                symbolName: category.symbolName,
                colorName: category.colorName,
                sortOrder: category.sortOrder,
                parentCategoryId: parentId
            )
        }

        return DeadlineCategory(
            id: category.id,
            name: category.name,
            symbolName: category.symbolName,
            colorName: category.colorName,
            sortOrder: category.sortOrder,
            parentCategoryId: nil
        )
    }

    private func firstNonEmpty<T>(_ collections: [T]...) -> [T] {
        collections.first { !$0.isEmpty } ?? []
    }

    private func categorySort(
        _ lhs: PersistedLifeCategory,
        _ rhs: PersistedLifeCategory
    ) -> Bool {
        if lhs.sortOrder == rhs.sortOrder {
            return lhs.name < rhs.name
        }

        return lhs.sortOrder < rhs.sortOrder
    }

    private func color(for colorName: String) -> Color {
        DeadlineCategoryPickerColor.color(for: colorName)
    }
}

enum DeadlineCategoryPickerColor {
    static func color(for colorName: String) -> Color {
        CategoryColor.color(for: colorName)
    }
}
