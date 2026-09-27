import SwiftData
import SwiftUI

struct FocusLifeCategoryChooserView: View {
    @ObservedObject var store: CalendarStore
    var fallbackCategories: [LifeCategory]
    var onFinish: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var queriedCategories: [PersistedLifeCategory]

    @State private var manuallyFetchedCategories: [PersistedLifeCategory] = []
    @State private var expandedGroupIds: Set<UUID> = []
    @State private var selectedCategory: LifeCategory?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if !activeTopLevelCategories.isEmpty {
                    customCategoryContent
                } else if !fallbackCategories.isEmpty {
                    fallbackContent
                } else {
                    ContentUnavailableView(
                        "No Life Categories",
                        systemImage: "tag",
                        description: Text("Create life categories before using them as focus items.")
                    )
                    .padding(.top, 40)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Choose Life Category")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
            }
        }
        .onAppear {
            refreshManualCategories()
        }
        .sheet(item: $selectedCategory) { category in
            NavigationStack {
                FocusItemConfigureFromCategoryView(
                    store: store,
                    category: category,
                    onCancel: {
                        selectedCategory = nil
                    },
                    onSave: {
                        selectedCategory = nil
                        onFinish()
                        dismiss()
                    }
                )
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
            ForEach(fallbackCategories) { category in
                Button {
                    selectedCategory = category
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: category.symbolName)
                            .foregroundStyle(color(for: category.colorName))
                            .frame(width: 24)

                        Text(category.name)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer()
                    }
                    .padding(.vertical, 11)
                    .padding(.horizontal, 12)
                    .background(rowBackground)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func categoryRow(_ category: PersistedLifeCategory) -> some View {
        let children = activeChildren(for: category)
        let canExpand = category.isGroup && !children.isEmpty
        let isExpanded = expandedGroupIds.contains(category.id)

        return HStack(spacing: 10) {
            Button {
                selectedCategory = lifeCategory(from: category)
            } label: {
                HStack(spacing: 10) {
                    categoryIcon(for: category)

                    Text(category.name)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer()
                }
                .padding(.vertical, 11)
                .padding(.leading, 12)
                .padding(.trailing, canExpand ? 0 : 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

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
                .accessibilityLabel(isExpanded ? "Collapse life category group" : "Expand life category group")
                .padding(.trailing, 8)
            }
        }
        .background(rowBackground)
    }

    private var rowBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.secondary.opacity(0.08))
    }

    private var categories: [PersistedLifeCategory] {
        let combinedCategories = firstNonEmpty(
            queriedCategories,
            manuallyFetchedCategories
        )

        return combinedCategories.sorted(by: categorySort)
    }

    private var activeTopLevelCategories: [PersistedLifeCategory] {
        categories
            .filter { category in
                !category.isArchived && category.parentId == nil
            }
            .sorted(by: categorySort)
    }

    private func activeChildren(for group: PersistedLifeCategory) -> [PersistedLifeCategory] {
        guard group.isGroup && !group.isArchived else {
            return []
        }

        return categories
            .filter { category in
                !category.isArchived && category.parentId == group.id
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
            .frame(width: 24, height: 24)
    }

    private func lifeCategory(from category: PersistedLifeCategory) -> LifeCategory {
        if let parentId = category.parentId,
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
        CategoryColor.color(for: colorName)
    }
}
