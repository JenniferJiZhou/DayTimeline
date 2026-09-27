import SwiftData
import SwiftUI

#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct LifeCategoryManagerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \PersistedLifeCategory.sortOrder)
    private var categories: [PersistedLifeCategory]
    @AppStorage(CustomAppearancePreferences.categoryThemeKey)
    private var categoryThemeRawValue = CategoryTheme.default.rawValue

    @State private var draftName = ""
    @State private var draftColorName = "blue"
    @State private var draftSymbolName = "circle"
    @State private var draftIsTaskCategory = false
    @State private var selectedParentIdValue = Self.noParentValue
    @State private var editingCategoryId: UUID?
    @State private var validationMessage: String?
    @State private var isShowingSymbolPicker = false
    @State private var isShowingCustomColorPicker = false
    @State private var pendingCustomColor = Color.blue
    @FocusState private var isNameFieldFocused: Bool

    private static let noParentValue = "none"
    private static let editorTopId = "categoryEditorTop"
    private let outerHorizontalPadding: CGFloat = 28

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        card(
                            title: isEditing ? "Edit Life Category" : "New Life Category",
                            titleFont: AppTypography.text(.headline),
                            topPadding: 8
                        ) {
                            editorContent
                        }
                        .id(Self.editorTopId)

                        card(
                            title: "Existing Categories",
                            titleFont: AppTypography.text(.title3, weight: .bold),
                            topPadding: 18
                        ) {
                            existingCategoriesContent
                        }
                    }
                    .padding(.horizontal, outerHorizontalPadding)
                    .padding(.top, 8)
                    .padding(.bottom, 16)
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
            .navigationTitle("Life Categories")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                ensureDefaultCategories()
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
        }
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

            Toggle("Show in Task Categories", isOn: $draftIsTaskCategory)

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
                                .frame(width: 20, height: 20)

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
                                    draftColorName == colorName
                                        ? Color.primary
                                        : Color.clear,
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
                Text("No visible life categories yet.")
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

            Text(category.name)
                .fontWeight(category.isGroup && category.parentId == nil ? .semibold : .regular)
                .lineLimit(1)

            Spacer(minLength: 16)

            Image(systemName: "line.3.horizontal")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 22, height: 28)
                .contentShape(Rectangle())
                .accessibilityLabel("Drag to reorder")

            Button("Edit") {
                beginEditing(category)
            }
            .buttonStyle(.borderless)

            Button("Remove", role: .destructive) {
                archive(category)
            }
            .buttonStyle(.borderless)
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
            !category.isArchived && category.parentId == nil
        }
    }

    private func visibleChildren(for group: PersistedLifeCategory) -> [PersistedLifeCategory] {
        guard group.isGroup && !group.isArchived else {
            return []
        }

        return sortedCategories.filter { category in
            !category.isArchived && category.parentId == group.id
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
                isTaskCategory: draftIsTaskCategory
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
            validationMessage = "Choose an active category group as the parent."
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
                isTaskCategory: draftIsTaskCategory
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
        draftIsTaskCategory = category.isTaskCategory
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
            validationMessage = "Choose an active category group as the parent."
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
        category.isTaskCategory = draftIsTaskCategory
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

    private func archive(_ category: PersistedLifeCategory) {
        category.isArchived = true
        category.updatedAt = .now
        saveModelChanges()

        if editingCategoryId == category.id {
            resetDraft()
        }
    }

    private func ensureDefaultCategories() {
        var currentCategories = categories
        var didChange = false

        func existingCategory(
            named name: String,
            parentId: UUID?
        ) -> PersistedLifeCategory? {
            let normalizedTarget = normalizedName(name)

            return currentCategories.first { category in
                category.parentId == parentId
                    && normalizedName(category.name) == normalizedTarget
            }
        }

        func insertSeed(
            _ seed: CategorySeed,
            parentId: UUID?
        ) {
            let category = PersistedLifeCategory(
                name: seed.name,
                symbolName: seed.symbolName,
                colorName: seed.colorName,
                parentId: parentId,
                sortOrder: seed.sortOrder,
                isGroup: seed.isGroup,
                isTaskCategory: seed.isTaskCategory
            )

            modelContext.insert(category)
            currentCategories.append(category)
            didChange = true
        }

        for seed in Self.defaultCategorySeeds where seed.parentName == nil {
            if existingCategory(named: seed.name, parentId: nil) != nil {
                continue
            }

            insertSeed(seed, parentId: nil)
        }

        for seed in Self.defaultCategorySeeds {
            guard let parentName = seed.parentName,
                  let parent = existingCategory(named: parentName, parentId: nil) else {
                continue
            }

            if existingCategory(named: seed.name, parentId: parent.id) != nil {
                continue
            }

            insertSeed(seed, parentId: parent.id)
        }

        for category in currentCategories {
            let hasChildren = currentCategories.contains { child in
                child.parentId == category.id
            }
            let hasActiveChildren = currentCategories.contains { child in
                child.parentId == category.id && !child.isArchived
            }
            let resolvedIsGroup = LifeCategoryHierarchyPolicy.resolvedIsGroup(
                existingIsGroup: category.isGroup,
                hasChildren: hasChildren
            )
            let resolvedIsArchived = LifeCategoryHierarchyPolicy.resolvedIsArchived(
                existingIsArchived: category.isArchived,
                hasActiveChildren: hasActiveChildren
            )

            if category.isGroup != resolvedIsGroup
                || category.isArchived != resolvedIsArchived {
                category.isGroup = resolvedIsGroup
                category.isArchived = resolvedIsArchived
                category.updatedAt = .now
                didChange = true
            }
        }

        if didChange {
            saveModelChanges()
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
        draftIsTaskCategory = false
        selectedParentIdValue = Self.noParentValue
        editingCategoryId = nil
        validationMessage = nil
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            validationMessage = "Unable to save category changes."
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
        CategoryColor.color(for: colorName)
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

    private static let defaultCategorySeeds = [
        CategorySeed(
            name: "Study",
            symbolName: "book.closed.fill",
            colorName: "blue",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: true,
            parentName: nil
        ),
        CategorySeed(
            name: "Build",
            symbolName: "hammer.fill",
            colorName: "purple",
            sortOrder: 1,
            isGroup: true,
            isTaskCategory: true,
            parentName: nil
        ),
        CategorySeed(
            name: "Projects",
            symbolName: "folder.fill",
            colorName: "purple",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: true,
            parentName: "Build"
        ),
        CategorySeed(
            name: "Flowers",
            symbolName: "camera.macro",
            colorName: "pink",
            sortOrder: 1,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Build"
        ),
        CategorySeed(
            name: "Rest",
            symbolName: "moon.fill",
            colorName: "indigo",
            sortOrder: 2,
            isGroup: true,
            isTaskCategory: false,
            parentName: nil
        ),
        CategorySeed(
            name: "Movie",
            symbolName: "film.fill",
            colorName: "indigo",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Rest"
        ),
        CategorySeed(
            name: "Music",
            symbolName: "music.note",
            colorName: "indigo",
            sortOrder: 1,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Rest"
        ),
        CategorySeed(
            name: "Nap",
            symbolName: "bed.double.fill",
            colorName: "gray",
            sortOrder: 2,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Rest"
        ),
        CategorySeed(
            name: "Admin",
            symbolName: "tray.full.fill",
            colorName: "orange",
            sortOrder: 3,
            isGroup: true,
            isTaskCategory: true,
            parentName: nil
        ),
        CategorySeed(
            name: "Chores",
            symbolName: "house.fill",
            colorName: "orange",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: true,
            parentName: "Admin"
        ),
        CategorySeed(
            name: "Forms",
            symbolName: "doc.text.fill",
            colorName: "orange",
            sortOrder: 1,
            isGroup: false,
            isTaskCategory: true,
            parentName: "Admin"
        ),
        CategorySeed(
            name: "Emails",
            symbolName: "envelope.fill",
            colorName: "orange",
            sortOrder: 2,
            isGroup: false,
            isTaskCategory: true,
            parentName: "Admin"
        ),
        CategorySeed(
            name: "Care",
            symbolName: "heart.fill",
            colorName: "pink",
            sortOrder: 4,
            isGroup: false,
            isTaskCategory: false,
            parentName: nil
        ),
        CategorySeed(
            name: "Connect",
            symbolName: "person.2.fill",
            colorName: "teal",
            sortOrder: 5,
            isGroup: false,
            isTaskCategory: false,
            parentName: nil
        ),
        CategorySeed(
            name: "Body",
            symbolName: "figure.run",
            colorName: "green",
            sortOrder: 6,
            isGroup: true,
            isTaskCategory: false,
            parentName: nil
        ),
        CategorySeed(
            name: "Workout",
            symbolName: "dumbbell.fill",
            colorName: "green",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Body"
        ),
        CategorySeed(
            name: "Yoga",
            symbolName: "figure.cooldown",
            colorName: "mint",
            sortOrder: 1,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Body"
        ),
        CategorySeed(
            name: "Stretching / Mobility",
            symbolName: "figure.cooldown",
            colorName: "mint",
            sortOrder: 2,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Body"
        ),
        CategorySeed(
            name: "Other",
            symbolName: "circle.grid.2x2.fill",
            colorName: "gray",
            sortOrder: 7,
            isGroup: false,
            isTaskCategory: true,
            parentName: nil
        ),
    ]
}

private struct CategorySeed {
    var name: String
    var symbolName: String
    var colorName: String
    var sortOrder: Int
    var isGroup: Bool
    var isTaskCategory: Bool
    var parentName: String? = nil
}

enum CategoryCustomColor {
    private static let prefix = "custom:#"

    static func isCustom(_ colorName: String) -> Bool {
        customHex(from: colorName) != nil
    }

    static func initialColor(for colorName: String) -> Color {
        color(from: colorName) ?? CategoryColor.color(for: colorName)
    }

    static func colorName(from color: Color) -> String {
        "custom:\(hexString(from: color) ?? "#007AFF")"
    }

    static func color(from colorName: String) -> Color? {
        guard let hex = customHex(from: colorName),
              let value = UInt64(hex, radix: 16)
        else {
            return nil
        }

        let red = Double((value & 0xFF0000) >> 16) / 255.0
        let green = Double((value & 0x00FF00) >> 8) / 255.0
        let blue = Double(value & 0x0000FF) / 255.0
        return Color(red: red, green: green, blue: blue)
    }

    private static func customHex(from colorName: String) -> String? {
        let trimmed = colorName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercased = trimmed.lowercased()
        guard lowercased.hasPrefix(prefix) else {
            return nil
        }

        let hex = String(lowercased.dropFirst(prefix.count))
        guard hex.count == 6,
              UInt64(hex, radix: 16) != nil
        else {
            return nil
        }

        return hex
    }

    private static func hexString(from color: Color) -> String? {
        guard let components = rgbComponents(from: color) else {
            return nil
        }

        return String(
            format: "#%02X%02X%02X",
            componentValue(components.red),
            componentValue(components.green),
            componentValue(components.blue)
        )
    }

    private static func componentValue(_ value: CGFloat) -> Int {
        min(255, max(0, Int((value * 255).rounded())))
    }

    private static func rgbComponents(from color: Color) -> (red: CGFloat, green: CGFloat, blue: CGFloat)? {
        #if os(macOS)
        guard let rgbColor = NSColor(color).usingColorSpace(.sRGB) else {
            return nil
        }

        return (rgbColor.redComponent, rgbColor.greenComponent, rgbColor.blueComponent)
        #else
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return nil
        }

        return (red, green, blue)
        #endif
    }
}

struct CategoryCustomColorPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Custom Color")
                    .font(AppTypography.text(.headline))

                Spacer()

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }

            ColorPicker("Selected color", selection: $selection, supportsOpacity: false)
                .controlSize(.large)
        }
        .padding(22)
        .frame(minWidth: 300, idealWidth: 340)
    }
}

enum CategoryDerivedColor {
    static func colorName(parentColorName: String, siblingIndex: Int) -> String {
        let palette = palette(parentColorName: parentColorName) ?? palette(from: namedColors["blue"]!)
        return palette[siblingIndex % palette.count]
    }

    static func palette(parentColorName: String) -> [String]? {
        if let family = CategoryColorFamily.family(for: parentColorName) {
            return family.subcategoryColorNames
        }

        guard let base = rgbComponents(for: parentColorName) else {
            return nil
        }

        return palette(from: base)
    }

    private enum Variation {
        case lighten(Double)
        case darken(Double)
        case soften(Double)
    }

    private static let variations: [Variation] = [
        .lighten(0.30),
        .lighten(0.18),
        .soften(0.18),
        .darken(0.14),
        .darken(0.26),
    ]

    private static let namedColors: [String: (red: Double, green: Double, blue: Double)] = [
        "blue": (0.00, 0.48, 1.00),
        "brown": (0.64, 0.52, 0.37),
        "cyan": (0.20, 0.68, 0.90),
        "deepblue": (0.08, 0.24, 0.68),
        "gray": (0.56, 0.56, 0.58),
        "green": (0.20, 0.78, 0.35),
        "indigo": (0.35, 0.34, 0.84),
        "lightgreen": (0.58, 0.86, 0.46),
        "lightpink": (1.00, 0.67, 0.78),
        "mint": (0.00, 0.78, 0.75),
        "orange": (1.00, 0.58, 0.00),
        "pink": (1.00, 0.18, 0.33),
        "purple": (0.69, 0.32, 0.87),
        "red": (0.95, 0.38, 0.33),
        "teal": (0.19, 0.69, 0.78),
        "yellow": (1.00, 0.80, 0.00),
    ]

    private static func rgbComponents(
        for colorName: String
    ) -> (red: Double, green: Double, blue: Double)? {
        if let custom = customRGBComponents(for: colorName) {
            return custom
        }

        return namedColors[colorName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    private static func palette(from base: (red: Double, green: Double, blue: Double)) -> [String] {
        variations.map { variation in
            colorName(from: apply(variation, to: base))
        }
    }

    private static func colorName(from color: (red: Double, green: Double, blue: Double)) -> String {
        String(
            format: "custom:#%02X%02X%02X",
            componentValue(color.red),
            componentValue(color.green),
            componentValue(color.blue)
        )
    }

    private static func customRGBComponents(
        for colorName: String
    ) -> (red: Double, green: Double, blue: Double)? {
        let trimmed = colorName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.hasPrefix("custom:#") else {
            return nil
        }

        let hex = String(trimmed.dropFirst("custom:#".count))
        guard hex.count == 6,
              let value = UInt64(hex, radix: 16)
        else {
            return nil
        }

        return (
            red: Double((value & 0xFF0000) >> 16) / 255.0,
            green: Double((value & 0x00FF00) >> 8) / 255.0,
            blue: Double(value & 0x0000FF) / 255.0
        )
    }

    private static func apply(
        _ variation: Variation,
        to color: (red: Double, green: Double, blue: Double)
    ) -> (red: Double, green: Double, blue: Double) {
        switch variation {
        case .lighten(let amount):
            return (
                red: blend(color.red, toward: 1, amount: amount),
                green: blend(color.green, toward: 1, amount: amount),
                blue: blend(color.blue, toward: 1, amount: amount)
            )
        case .darken(let amount):
            return (
                red: blend(color.red, toward: 0, amount: amount),
                green: blend(color.green, toward: 0, amount: amount),
                blue: blend(color.blue, toward: 0, amount: amount)
            )
        case .soften(let amount):
            return (
                red: blend(color.red, toward: 0.52, amount: amount),
                green: blend(color.green, toward: 0.52, amount: amount),
                blue: blend(color.blue, toward: 0.52, amount: amount)
            )
        }
    }

    private static func blend(_ value: Double, toward target: Double, amount: Double) -> Double {
        value + (target - value) * amount
    }

    private static func componentValue(_ value: Double) -> Int {
        min(255, max(0, Int((value * 255).rounded())))
    }
}
