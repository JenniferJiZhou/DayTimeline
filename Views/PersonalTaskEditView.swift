import SwiftUI

struct PersonalTaskEditView: View {
    var item: PersistedPersonalTaskItem
    var fallbackCategories: [LifeCategory]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @FocusState private var isTitleFocused: Bool
    @State private var title: String
    @State private var note: String
    @State private var hasTargetDate: Bool
    @State private var targetDate: Date
    @State private var selectedCategory: LifeCategory?
    @State private var projectColorHex: String
    @State private var projectSymbolName: String

    init(item: PersistedPersonalTaskItem, fallbackCategories: [LifeCategory]) {
        self.item = item
        self.fallbackCategories = fallbackCategories
        _title = State(initialValue: item.title)
        _note = State(initialValue: item.note)
        _hasTargetDate = State(initialValue: item.targetDate != nil)
        _targetDate = State(initialValue: item.targetDate ?? Date())
        _selectedCategory = State(
            initialValue: Self.category(
                named: item.categoryName,
                fallbackCategories: fallbackCategories
            ) ?? Self.defaultGrowthCategory(in: fallbackCategories)
        )
        _projectColorHex = State(initialValue: item.projectColorHex)
        _projectSymbolName = State(initialValue: item.projectSymbolName)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Title", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .focused($isTitleFocused)

                if kind == .growth {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Category")
                            .font(AppTypography.text(.subheadline, weight: .semibold))
                            .foregroundStyle(.secondary)

                        LifeCategoryPickerControl(
                            selectedCategory: $selectedCategory,
                            fallbackCategories: fallbackCategories
                        )
                    }
                }

                if kind == .project {
                    PersonalTaskProjectVisualPicker(
                        colorHex: $projectColorHex,
                        symbolName: $projectSymbolName
                    )
                }

                TextField("Note", text: $note, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...6)

                if supportsTargetDate {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(targetDateToggleTitle, isOn: $hasTargetDate)

                        if hasTargetDate {
                            DatePicker(
                                "Date",
                                selection: $targetDate,
                                displayedComponents: [.date]
                            )
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Edit \(kind.displayName)")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    save()
                    dismiss()
                }
                .disabled(trimmedTitle.isEmpty)
            }
        }
        .onAppear {
            isTitleFocused = true
        }
    }

    private var kind: PersonalTaskKind {
        PersonalTaskKind(rawValue: item.kindRawValue) ?? .project
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedNote: String {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var supportsTargetDate: Bool {
        kind == .lookingForward || kind == .growth
    }

    private var targetDateToggleTitle: String {
        kind == .growth ? "Hope to finish by" : "Add date"
    }

    private func save() {
        item.title = trimmedTitle
        item.note = trimmedNote
        item.targetDate = supportsTargetDate && hasTargetDate ? targetDate : nil
        item.categoryName = kind == .growth ? selectedCategoryName : nil
        item.colorHex = kind == .project ? projectColorHex : item.colorHex
        item.symbolName = kind == .project ? projectSymbolName : item.symbolName
        item.updatedAt = .now
        saveModelChanges()
    }

    private var selectedCategoryName: String? {
        selectedCategory?.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func category(
        named name: String?,
        fallbackCategories: [LifeCategory]
    ) -> LifeCategory? {
        guard let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmedName.isEmpty
        else {
            return nil
        }

        return fallbackCategories.first {
            $0.name.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame
        } ?? LifeCategory(
            id: UUID(),
            name: trimmedName,
            symbolName: "tag",
            colorName: "gray",
            sortOrder: 0
        )
    }

    private static func defaultGrowthCategory(in categories: [LifeCategory]) -> LifeCategory? {
        categories.first {
            $0.name.localizedCaseInsensitiveCompare("Study") == .orderedSame
        } ?? categories.first
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save personal task item: \(error)")
        }
    }
}
