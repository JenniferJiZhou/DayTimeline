import SwiftData
import SwiftUI

extension Notification.Name {
    /// Posted when a category manager opened from a picker sheet closes. The
    /// manager saves straight to the model context, so the app reloads
    /// CalendarStore, which keeps value copies of categories.
    static let lifeCategoriesEdited = Notification.Name("DayTimeline.lifeCategoriesEdited")
}

struct LifeCategoryPickerControl: View {
    @Binding var selectedCategory: LifeCategory?
    var fallbackCategories: [LifeCategory]
    var disabledCategoryIDs: Set<UUID> = []
    var selectableCategoryIDs: Set<UUID>? = nil
    var onDismiss: (() -> Void)? = nil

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
                    Image(systemName: "tag")
                        .foregroundStyle(.secondary)
                        .frame(width: 22)

                    Text("Choose Category")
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
        .accessibilityLabel("Category")
        .onAppear {
            ensureSelection()
        }
        .sheet(isPresented: $isShowingPicker, onDismiss: onDismiss) {
            LifeCategoryPickerSheet(
                queriedCategories: persistedCategories,
                fallbackCategories: fallbackCategories,
                selectedCategory: $selectedCategory,
                disabledCategoryIDs: disabledCategoryIDs,
                selectableCategoryIDs: selectableCategoryIDs,
                isPresented: $isShowingPicker
            )
        }
    }

    private func ensureSelection() {
        guard selectedCategory == nil else {
            return
        }

        if let firstPersistedCategory = activeTopLevelCategories.first(where: isCategorySelectable) {
            selectedCategory = lifeCategory(from: firstPersistedCategory)
        } else {
            selectedCategory = fallbackCategories.first(where: isCategorySelectable)
        }
    }

    private func isCategorySelectable(_ category: PersistedLifeCategory) -> Bool {
        isCategorySelectable(category.id)
    }

    private func isCategorySelectable(_ category: LifeCategory) -> Bool {
        isCategorySelectable(category.id)
    }

    private func isCategorySelectable(_ categoryID: UUID) -> Bool {
        !disabledCategoryIDs.contains(categoryID)
            && (selectableCategoryIDs?.contains(categoryID) ?? true)
    }

    private var activeTopLevelCategories: [PersistedLifeCategory] {
        persistedCategories
            .filter { category in
                !category.isArchived && isTopLevel(category)
            }
            .sorted(by: categorySort)
    }

    private func lifeCategory(from category: PersistedLifeCategory) -> LifeCategory {
        if let parentId = parentId(for: category),
           let parent = persistedCategories.first(where: { $0.id == parentId }) {
            return LifeCategory(
                id: category.id,
                name: "\(parent.name) / \(category.name)",
                symbolName: category.symbolName,
                colorName: category.colorName,
                sortOrder: category.sortOrder
            )
        }

        return LifeCategory(
            id: category.id,
            name: category.name,
            symbolName: category.symbolName,
            colorName: category.colorName,
            sortOrder: category.sortOrder
        )
    }

    private func isTopLevel(_ category: PersistedLifeCategory) -> Bool {
        parentId(for: category) == nil
    }

    private func parentId(for category: PersistedLifeCategory) -> UUID? {
        guard let value = category.parentIdValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else {
            return nil
        }

        return UUID(uuidString: value)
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
        LifeCategoryPickerColor.color(for: colorName)
    }
}

private struct LifeCategoryPickerSheet: View {
    var queriedCategories: [PersistedLifeCategory]
    var fallbackCategories: [LifeCategory]
    @Binding var selectedCategory: LifeCategory?
    var disabledCategoryIDs: Set<UUID>
    var selectableCategoryIDs: Set<UUID>?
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
            .navigationTitle("Choose Category")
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
                LifeCategoryManagerView()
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
            Text("Default Categories")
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
                .disabled(!isCategorySelectable(category.id))
                .opacity(isCategorySelectable(category.id) ? 1 : 0.45)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No categories available")
                .font(AppTypography.text(.headline))

            Text("Create or restore life categories before choosing one here.")
                .font(AppTypography.text(.subheadline))
                .foregroundStyle(.secondary)

            Button {
                isShowingManager = true
            } label: {
                Label("Manage Categories", systemImage: "slider.horizontal.3")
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
                Label("Manage Categories...", systemImage: "slider.horizontal.3")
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
        let canSelect = isCategorySelectable(category.id)

        return HStack(spacing: 10) {
            if canSelect {
                Button {
                    selectedCategory = lifeCategory(from: category)
                    isPresented = false
                } label: {
                    categoryLabel(category, canExpand: canExpand)
                }
                .buttonStyle(.plain)
            } else {
                categoryLabel(category, canExpand: canExpand)
                    .foregroundStyle(.secondary)
                    .opacity(disabledCategoryIDs.contains(category.id) ? 0.45 : 0.72)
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
                .accessibilityLabel(isExpanded ? "Collapse category group" : "Expand category group")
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

            Text(category.name)
                .foregroundStyle(.primary)
                .lineLimit(1)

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
                !category.isArchived && isTopLevel(category)
            }
            .sorted(by: categorySort)
    }

    private func activeChildren(for group: PersistedLifeCategory) -> [PersistedLifeCategory] {
        guard group.isGroup && !group.isArchived else {
            return []
        }

        return categories
            .filter { category in
                !category.isArchived && parentId(for: category) == group.id
            }
            .sorted(by: categorySort)
    }

    private func isCategorySelectable(_ categoryID: UUID) -> Bool {
        !disabledCategoryIDs.contains(categoryID)
            && (selectableCategoryIDs?.contains(categoryID) ?? true)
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
        Group {
            if category.isGroup && isTopLevel(category) {
                Image(systemName: category.symbolName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(color(for: category.colorName))
            } else {
                Image(systemName: category.symbolName)
                    .font(.callout.weight(.regular))
                    .foregroundStyle(color(for: category.colorName))
                    .opacity(0.82)
            }
        }
        .frame(width: 24, height: 24)
    }

    private func lifeCategory(from category: PersistedLifeCategory) -> LifeCategory {
        if let parentId = parentId(for: category),
           let parent = categories.first(where: { $0.id == parentId }) {
            return LifeCategory(
                id: category.id,
                name: "\(parent.name) / \(category.name)",
                symbolName: category.symbolName,
                colorName: category.colorName,
                sortOrder: category.sortOrder
            )
        }

        return LifeCategory(
            id: category.id,
            name: category.name,
            symbolName: category.symbolName,
            colorName: category.colorName,
            sortOrder: category.sortOrder
        )
    }

    private func isTopLevel(_ category: PersistedLifeCategory) -> Bool {
        parentId(for: category) == nil
    }

    private func parentId(for category: PersistedLifeCategory) -> UUID? {
        guard let value = category.parentIdValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else {
            return nil
        }

        return UUID(uuidString: value)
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
        LifeCategoryPickerColor.color(for: colorName)
    }
}

private enum LifeCategoryPickerColor {
    static func color(for colorName: String) -> Color {
        CategoryColor.color(for: colorName)
    }
}
