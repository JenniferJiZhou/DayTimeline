import SwiftData
import SwiftUI

struct DeadlineCategoryManagerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var categories: [PersistedLifeCategory]
    @AppStorage(CustomAppearancePreferences.categoryThemeKey)
    private var categoryThemeRawValue = CategoryTheme.default.rawValue

    @State private var draftName = ""
    @State private var draftColorName = "blue"
    @State private var draftSymbolName = "circle"
    @State private var selectedParentIdValue = Self.noParentValue
    @State private var editingCategoryId: UUID?
    @State private var validationMessage: String?
    @State private var isShowingSymbolPicker = false
    @State private var isShowingLifeCategoryChooser = false
    @State private var isShowingCustomColorPicker = false
    @State private var pendingCustomColor = Color.blue
    @FocusState private var isNameFieldFocused: Bool

    private static let noParentValue = "none"
    private static let editorTopId = "taskCategoryEditorTop"
    private let outerHorizontalPadding: CGFloat = 28

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        chooseLifeCategoryButton

                        card(
                            title: isEditing ? "Edit Task Category" : "New Task Category",
                            titleFont: AppTypography.text(.headline),
                            topPadding: 14
                        ) {
                            editorContent
                        }
                        .id(Self.editorTopId)

                        card(
                            title: "Task Categories",
                            titleFont: AppTypography.text(.title3, weight: .bold),
                            topPadding: 18
                        ) {
                            existingCategoriesContent
                        }
                    }
                    .padding(.horizontal, outerHorizontalPadding)
                    .padding(.vertical, 16)
                    .frame(maxWidth: 820)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: editingCategoryId) { _, newValue in
                    guard newValue != nil else {
                        return
                    }

                    withAnimation(.easeInOut(duration: 0.18)) {
                        proxy.scrollTo(Self.editorTopId, anchor: .top)
                    }

                    isNameFieldFocused = true
                }
            }
            .navigationTitle("Task Categories")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $isShowingSymbolPicker) {
                symbolPickerSheet
            }
            .sheet(isPresented: $isShowingCustomColorPicker) {
                CategoryCustomColorPickerSheet(
                    selection: Binding(
                        get: {
                            pendingCustomColor
                        },
                        set: { color in
                            pendingCustomColor = color
                            draftColorName = CategoryCustomColor.colorName(from: color)
                        }
                    )
                )
            }
            .sheet(isPresented: $isShowingLifeCategoryChooser) {
                TaskLifeCategoryChooserView { category in
                    markAsTaskCategory(category)
                }
            }
        }
    }

    private var chooseLifeCategoryButton: some View {
        Button {
            isShowingLifeCategoryChooser = true
        } label: {
            Label("Choose from Life Category", systemImage: "tag")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private func card<Content: View>(
        title: String,
        titleFont: Font,
        topPadding: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(titleFont)

            content()
        }
        .padding(.horizontal, 18)
        .padding(.top, topPadding)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.background)
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        )
    }

    private var editorContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Name", text: $draftName)
                .textFieldStyle(.roundedBorder)
                .focused($isNameFieldFocused)

            if isEditing, editingCategory?.isGroup == true {
                Text("Parent stays unchanged for category groups.")
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
            } else {
                parentPicker
            }

            colorSelector
            symbolSelector

            if let validationMessage {
                Text(validationMessage)
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.red)
            }

            actionRow
        }
    }

    private var colorSelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Color")
                .font(AppTypography.text(.subheadline, weight: .semibold))

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 28), spacing: 3)],
                alignment: .leading,
                spacing: 5
            ) {
                ForEach(visibleColorOptions, id: \.self) { colorName in
                    Button {
                        draftColorName = colorName
                    } label: {
                        ZStack {
                            Circle()
                                .fill(color(for: colorName))
                                .frame(width: 26, height: 26)

                            if draftColorName == colorName {
                                Image(systemName: "checkmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding(4)
                        .overlay {
                            Circle()
                                .stroke(
                                    draftColorName == colorName ? Color.primary : Color.clear,
                                    lineWidth: 2
                                )
                        }
                    }
                    .frame(width: 28, height: 28)
                    .buttonStyle(.plain)
                    .accessibilityLabel(colorAccessibilityLabel(for: colorName))
                }

                customColorPicker
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var customColorPicker: some View {
        Button {
            pendingCustomColor = CategoryCustomColor.initialColor(for: draftColorName)
            isShowingCustomColorPicker = true
        } label: {
            customColorSwatch
        }
        .buttonStyle(.plain)
        .frame(width: 28, height: 28)
        .accessibilityLabel("Custom color")
    }

    private var customColorSwatch: some View {
        let isCustomColor = CategoryCustomColor.isCustom(draftColorName)
        let isSelected = isCustomColorPickerSelection

        return ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        colors: [.red, .orange, .yellow, .green, .blue, .purple, .red],
                        center: .center
                    )
                )
                .frame(width: 20, height: 20)

            if isCustomColor {
                Circle()
                    .fill(color(for: draftColorName))
                    .frame(width: 14, height: 14)
            }

            if isSelected {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
            }
        }
        .padding(4)
        .overlay {
            Circle()
                .stroke(isSelected ? Color.primary : Color.clear, lineWidth: 2)
        }
        .frame(width: 28, height: 28)
    }

    private var visibleColorOptions: [String] {
        guard let parentId = selectedParentId,
              let parent = categories.first(where: { $0.id == parentId }),
              let parentPalette = CategoryDerivedColor.palette(parentColorName: parent.colorName)
        else {
            if CategoryTheme.resolved(rawValue: categoryThemeRawValue) == .gradientFamilies {
                return CategoryColorFamily.allCases.map(\.rawValue)
            }
            return CategoryTheme.presetRoles
        }

        return parentPalette
    }

    private var isCustomColorPickerSelection: Bool {
        CategoryCustomColor.isCustom(draftColorName)
            && !visibleColorOptions.contains(draftColorName)
    }

    private var parentPicker: some View {
        Picker("Parent", selection: parentSelectionBinding) {
            Text("None").tag(Self.noParentValue)

            ForEach(parentGroupOptions, id: \.id) { group in
                Text(group.name).tag(group.id.uuidString)
            }
        }
    }

    private var parentSelectionBinding: Binding<String> {
        Binding(
            get: {
                selectedParentIdValue
            },
            set: { newValue in
                guard selectedParentIdValue != newValue else {
                    return
                }

                selectedParentIdValue = newValue
                applyParentDerivedColorSuggestion()
            }
        )
    }

    private func colorAccessibilityLabel(for colorName: String) -> String {
        if CategoryCustomColor.isCustom(colorName) {
            return "Suggested parent color"
        }

        return colorName.capitalized
    }

    private var symbolSelector: some View {
        HStack(spacing: 12) {
            Text("Symbol")
                .font(AppTypography.text(.subheadline, weight: .semibold))

            Spacer()

            Button {
                isShowingSymbolPicker = true
            } label: {
                Image(systemName: draftSymbolName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(color(for: draftColorName))
                    .frame(width: 32, height: 32)
                    .background(
                        Circle()
                            .fill(color(for: draftColorName).opacity(0.14))
                    )
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Change symbol")
        }
    }

    private var symbolPickerSheet: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 48), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(Self.symbolOptions, id: \.self) { symbolName in
                        Button {
                            draftSymbolName = symbolName
                            isShowingSymbolPicker = false
                        } label: {
                            Image(systemName: symbolName)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(
                                    draftSymbolName == symbolName
                                        ? color(for: draftColorName)
                                        : .primary
                                )
                                .frame(width: 44, height: 44)
                                .background(
                                    Circle()
                                        .fill(
                                            draftSymbolName == symbolName
                                                ? color(for: draftColorName).opacity(0.16)
                                                : Color.secondary.opacity(0.10)
                                        )
                                )
                                .overlay {
                                    Circle()
                                        .stroke(
                                            draftSymbolName == symbolName
                                                ? color(for: draftColorName)
                                                : Color.clear,
                                            lineWidth: 2
                                        )
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(symbolName)
                    }
                }
                .padding(24)
            }
            .navigationTitle("Choose Symbol")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        isShowingSymbolPicker = false
                    }
                }
            }
        }
    }

    private var actionRow: some View {
        HStack {
            if isEditing {
                Button("Cancel") {
                    resetDraft()
                }

                Spacer()

                if let editingCategory, editingCategory.isTaskCategory {
                    Button("Remove from Task Categories", role: .destructive) {
                        removeFromTaskCategories(editingCategory)
                    }
                    .buttonStyle(.borderless)
                }

                Button("Save") {
                    saveEditedCategory()
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Create Group") {
                    createGroup()
                }

                Spacer()

                Button("Create Category") {
                    createCategory()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.top, 4)
    }

    private var existingCategoriesContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if visibleTopLevelCategories.isEmpty {
                Text("No task categories yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(visibleTopLevelCategories, id: \.id) { category in
                    reorderableCategoryRow(category)

                    if category.isGroup {
                        ForEach(visibleChildren(for: category), id: \.id) { child in
                            reorderableCategoryRow(child)
                                .padding(.leading, 28)
                        }
                    }
                }
            }
        }
    }

    private func categoryRow(_ category: PersistedLifeCategory) -> some View {
        HStack(spacing: 12) {
            categoryIcon(for: category)

            VStack(alignment: .leading, spacing: 2) {
                Text(category.name)
                    .fontWeight(category.isGroup && category.parentId == nil ? .semibold : .regular)
                    .lineLimit(1)

                if !category.isTaskCategory {
                    Text("Life category group")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 16)

            Image(systemName: "line.3.horizontal")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 22, height: 28)
                .contentShape(Rectangle())
                .accessibilityLabel("Drag to reorder")

            if category.isTaskCategory {
                Button("Edit") {
                    beginEditing(category)
                }
                .buttonStyle(.borderless)

                Button("Remove", role: .destructive) {
                    removeFromTaskCategories(category)
                }
                .buttonStyle(.borderless)
            } else {
                Button("Add") {
                    markAsTaskCategory(category)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.secondary.opacity(0.06))
        )
        .contentShape(Rectangle())
    }

    private func reorderableCategoryRow(_ category: PersistedLifeCategory) -> some View {
        categoryRow(category)
            .draggable(category.id.uuidString)
            .dropDestination(for: String.self) { draggedIds, _ in
                guard let draggedIdValue = draggedIds.first,
                      let draggedId = UUID(uuidString: draggedIdValue)
                else {
                    return false
                }

                return reorderCategory(draggedId: draggedId, targetId: category.id)
            }
    }

    private func categoryIcon(for category: PersistedLifeCategory) -> some View {
        let categoryColor = color(for: category.colorName)
        let isContainer = category.isGroup

        return ZStack {
            Circle()
                .fill(isContainer ? categoryColor.opacity(0.18) : Color.clear)

            Circle()
                .stroke(
                    isContainer ? Color.clear : categoryColor.opacity(0.70),
                    lineWidth: isContainer ? 0 : 1.5
                )

            Image(systemName: category.symbolName)
                .font(isContainer
                    ? AppTypography.text(.body, weight: .semibold)
                    : AppTypography.text(.caption, weight: .semibold))
                .foregroundStyle(categoryColor)
        }
        .opacity(category.isTaskCategory ? 1 : 0.65)
        .frame(width: 28, height: 28)
    }

    private var isEditing: Bool {
        editingCategoryId != nil
    }

    private var parentGroupOptions: [PersistedLifeCategory] {
        sortedCategories.filter { category in
            category.isGroup && !category.isArchived && category.parentId == nil
        }
    }

    private var visibleTopLevelCategories: [PersistedLifeCategory] {
        sortedCategories.filter { category in
            !category.isArchived
                && category.parentId == nil
                && (category.isTaskCategory || !visibleChildren(for: category).isEmpty)
        }
    }

    private func visibleChildren(for group: PersistedLifeCategory) -> [PersistedLifeCategory] {
        guard group.isGroup && !group.isArchived else {
            return []
        }

        return sortedCategories.filter { category in
            !category.isArchived && category.parentId == group.id && category.isTaskCategory
        }
    }

    private var sortedCategories: [PersistedLifeCategory] {
        categories.sorted(by: categorySort)
    }

    private var selectedParentId: UUID? {
        guard selectedParentIdValue != Self.noParentValue else {
            return nil
        }

        return UUID(uuidString: selectedParentIdValue)
    }

    private var editingCategory: PersistedLifeCategory? {
        guard let editingCategoryId else {
            return nil
        }

        return categories.first { $0.id == editingCategoryId }
    }

    private func createGroup() {
        let name = trimmedDraftName()
        guard validateName(name) else {
            return
        }
        guard !hasDuplicateActiveCategory(name: name, parentId: nil) else {
            validationMessage = "A top-level category with this name already exists."
            return
        }

        modelContext.insert(
            PersistedLifeCategory(
                name: name,
                symbolName: draftSymbolName,
                colorName: draftColorName,
                parentId: nil,
                sortOrder: nextSortOrder(parentId: nil),
                isGroup: true,
                isTaskCategory: true
            )
        )
        saveModelChanges()
        resetDraft()
    }

    private func createCategory() {
        let name = trimmedDraftName()
        guard validateName(name) else {
            return
        }

        let parentId = selectedParentId
        if let parentId,
           !parentGroupOptions.contains(where: { $0.id == parentId }) {
            validationMessage = "Choose an active life category group as the parent."
            return
        }

        guard !hasDuplicateActiveCategory(name: name, parentId: parentId) else {
            validationMessage = parentId == nil
                ? "A top-level category with this name already exists."
                : "A category with this name already exists under that group."
            return
        }

        modelContext.insert(
            PersistedLifeCategory(
                name: name,
                symbolName: draftSymbolName,
                colorName: draftColorName,
                parentId: parentId,
                sortOrder: nextSortOrder(parentId: parentId),
                isGroup: false,
                isTaskCategory: true
            )
        )
        saveModelChanges()
        resetDraft()
    }

    private func beginEditing(_ category: PersistedLifeCategory) {
        editingCategoryId = category.id
        draftName = category.name
        draftColorName = category.colorName
        draftSymbolName = category.symbolName
        selectedParentIdValue = category.parentId?.uuidString ?? Self.noParentValue
        validationMessage = nil
    }

    private func saveEditedCategory() {
        guard let category = editingCategory else {
            resetDraft()
            return
        }

        let name = trimmedDraftName()
        guard validateName(name) else {
            return
        }
        let parentId = category.isGroup ? category.parentId : selectedParentId
        if let parentId,
           !parentGroupOptions.contains(where: { $0.id == parentId }) {
            validationMessage = "Choose an active life category group as the parent."
            return
        }

        guard !hasDuplicateActiveCategory(
            name: name,
            parentId: parentId,
            excluding: category.id
        ) else {
            validationMessage = parentId == nil
                ? "A top-level category with this name already exists."
                : "A category with this name already exists under that group."
            return
        }

        let didChangeParent = category.parentId != parentId
        let didChangeColor = category.colorName != draftColorName
        category.name = name
        category.colorName = draftColorName
        category.symbolName = draftSymbolName
        category.isTaskCategory = true
        if !category.isGroup {
            category.parentId = parentId
            if didChangeParent {
                category.sortOrder = nextSortOrder(parentId: parentId, excluding: category.id)
            }
        }
        category.updatedAt = .now
        if didChangeColor, category.isGroup {
            applySelectedFamilyToChildren(of: category)
        }
        saveModelChanges()
        resetDraft()
    }

    private func applySelectedFamilyToChildren(of category: PersistedLifeCategory) {
        guard let family = CategoryColorFamily.family(for: category.colorName) else {
            return
        }

        let palette = family.subcategoryColorNames
        let children = categories
            .filter { !$0.isArchived && $0.parentId == category.id }
            .sorted(by: categorySort)

        for (index, child) in children.enumerated() {
            child.colorName = palette[index % palette.count]
            child.updatedAt = .now
        }
    }

    private func markAsTaskCategory(_ category: PersistedLifeCategory) {
        let categoryIds = categoryAndDescendantIds(for: category)
        for category in categories where categoryIds.contains(category.id) {
            category.isTaskCategory = true
            category.updatedAt = .now
        }

        saveModelChanges()
        resetDraft()
    }

    private func categoryAndDescendantIds(for category: PersistedLifeCategory) -> Set<UUID> {
        var ids: Set<UUID> = [category.id]

        func collectDescendants(of parentId: UUID) {
            let children = categories.filter { child in
                !child.isArchived && child.parentId == parentId
            }

            for child in children {
                ids.insert(child.id)
                collectDescendants(of: child.id)
            }
        }

        collectDescendants(of: category.id)
        return ids
    }

    private func removeFromTaskCategories(_ category: PersistedLifeCategory) {
        category.isTaskCategory = false
        category.updatedAt = .now
        saveModelChanges()

        if editingCategoryId == category.id {
            resetDraft()
        }
    }

    private func trimmedDraftName() -> String {
        draftName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func validateName(_ name: String) -> Bool {
        guard !name.isEmpty else {
            validationMessage = "Enter a category name."
            return false
        }

        validationMessage = nil
        return true
    }

    private func hasDuplicateActiveCategory(
        name: String,
        parentId: UUID?,
        excluding excludedId: UUID? = nil
    ) -> Bool {
        let normalizedTarget = normalizedName(name)

        return categories.contains { category in
            category.id != excludedId
                && !category.isArchived
                && category.parentId == parentId
                && normalizedName(category.name) == normalizedTarget
        }
    }

    private func nextSortOrder(parentId: UUID?) -> Int {
        let matchingCategories = categories.filter { category in
            !category.isArchived && category.parentId == parentId
        }

        return (matchingCategories.map(\.sortOrder).max() ?? -1) + 1
    }

    private func nextSortOrder(parentId: UUID?, excluding excludedId: UUID) -> Int {
        let matchingCategories = categories.filter { category in
            category.id != excludedId && !category.isArchived && category.parentId == parentId
        }

        return (matchingCategories.map(\.sortOrder).max() ?? -1) + 1
    }

    private func applyParentDerivedColorSuggestion() {
        guard let parentId = selectedParentId,
              let parent = categories.first(where: { $0.id == parentId })
        else {
            return
        }

        let siblingCount = categories.filter { category in
            category.id != editingCategoryId
                && !category.isArchived
                && category.parentId == parentId
        }.count

        draftColorName = CategoryDerivedColor.colorName(
            parentColorName: parent.colorName,
            siblingIndex: siblingCount
        )
    }

    private func reorderCategory(draggedId: UUID, targetId: UUID) -> Bool {
        guard draggedId != targetId,
              let draggedCategory = categories.first(where: { $0.id == draggedId }),
              let targetCategory = categories.first(where: { $0.id == targetId }),
              !draggedCategory.isArchived,
              !targetCategory.isArchived,
              draggedCategory.parentId == targetCategory.parentId
        else {
            return false
        }

        let parentId = draggedCategory.parentId
        var siblings = sortedCategories.filter { category in
            !category.isArchived && category.parentId == parentId
        }

        guard let sourceIndex = siblings.firstIndex(where: { $0.id == draggedId }),
              let targetIndex = siblings.firstIndex(where: { $0.id == targetId })
        else {
            return false
        }

        let movedCategory = siblings.remove(at: sourceIndex)
        siblings.insert(movedCategory, at: targetIndex)

        for (index, category) in siblings.enumerated() {
            category.sortOrder = index
            category.updatedAt = .now
        }

        saveModelChanges()
        return true
    }

    private func resetDraft() {
        draftName = ""
        draftColorName = "blue"
        draftSymbolName = "circle"
        selectedParentIdValue = Self.noParentValue
        editingCategoryId = nil
        validationMessage = nil
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            validationMessage = "Unable to save task category changes."
        }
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

    private func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func color(for colorName: String) -> Color {
        DeadlineCategoryPickerColor.color(for: colorName)
    }

    private static let symbolOptions = [
        "circle",
        "book.closed",
        "book.closed.fill",
        "books.vertical",
        "graduationcap",
        "tray",
        "tray.full.fill",
        "hammer.fill",
        "folder",
        "folder.fill",
        "doc.text",
        "doc.text.fill",
        "pencil",
        "laptopcomputer",
        "calendar",
        "clock",
        "alarm",
        "figure.run",
        "figure.walk",
        "figure.cooldown",
        "dumbbell",
        "dumbbell.fill",
        "flame",
        "person.2",
        "person.2.fill",
        "bubble.left.and.bubble.right",
        "phone",
        "envelope",
        "envelope.fill",
        "airplane",
        "car",
        "tram",
        "house",
        "house.fill",
        "bed.double",
        "bed.double.fill",
        "moon",
        "moon.fill",
        "cup.and.saucer",
        "fork.knife",
        "leaf",
        "tree",
        "camera",
        "camera.macro",
        "film.fill",
        "music.note",
        "paintbrush",
        "heart",
        "heart.fill",
        "star",
        "checkmark.circle",
        "circle.grid.2x2.fill",
        "4.circle",
    ]
}

private struct TaskLifeCategoryChooserView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var categories: [PersistedLifeCategory]
    @State private var expandedGroupIds: Set<UUID> = []

    let onSelect: (PersistedLifeCategory) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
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
                .padding(18)
            }
            .navigationTitle("Choose Life Category")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func categoryRow(_ category: PersistedLifeCategory) -> some View {
        let children = activeChildren(for: category)
        let canExpand = category.isGroup && !children.isEmpty
        let isExpanded = expandedGroupIds.contains(category.id)

        return HStack(spacing: 10) {
            Button {
                onSelect(category)
                dismiss()
            } label: {
                HStack(spacing: 10) {
                    categoryIcon(for: category)

                    Text(CategoryNameFormatting.displayName(displayName(for: category)))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer()

                    if category.isTaskCategory {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 10)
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
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
    }

    private var activeTopLevelCategories: [PersistedLifeCategory] {
        sortedCategories.filter { category in
            !category.isArchived && category.parentId == nil
        }
    }

    private func activeChildren(for group: PersistedLifeCategory) -> [PersistedLifeCategory] {
        guard group.isGroup && !group.isArchived else {
            return []
        }

        return sortedCategories.filter { category in
            !category.isArchived && category.parentId == group.id
        }
    }

    private func categoryIcon(for category: PersistedLifeCategory) -> some View {
        let categoryColor = color(for: category.colorName)
        let isContainer = category.isGroup

        return ZStack {
            Circle()
                .fill(isContainer ? categoryColor.opacity(0.18) : Color.clear)

            Circle()
                .stroke(
                    isContainer ? Color.clear : categoryColor.opacity(0.70),
                    lineWidth: isContainer ? 0 : 1.5
                )

            Image(systemName: category.symbolName)
                .font(isContainer
                    ? AppTypography.text(.callout, weight: .semibold)
                    : AppTypography.text(.caption, weight: .semibold))
                .foregroundStyle(categoryColor)
        }
        .frame(width: 26, height: 26)
    }

    private var sortedCategories: [PersistedLifeCategory] {
        categories.sorted(by: categorySort)
    }

    private func displayName(for category: PersistedLifeCategory) -> String {
        guard let parentId = category.parentId,
              let parent = categories.first(where: { $0.id == parentId }) else {
            return category.name
        }

        return "\(parent.name) / \(category.name)"
    }

    private func toggleExpanded(_ groupId: UUID) {
        if expandedGroupIds.contains(groupId) {
            expandedGroupIds.remove(groupId)
        } else {
            expandedGroupIds.insert(groupId)
        }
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
