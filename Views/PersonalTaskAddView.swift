import SwiftUI

struct PersonalTaskAddView: View {
    var kind: PersonalTaskKind
    var fallbackCategories: [LifeCategory]
    var onCancel: () -> Void
    var onSave: (String, String, Date?, String?, String?, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool
    @State private var title = ""
    @State private var note = ""
    @State private var hasTargetDate = false
    @State private var targetDate = Date()
    @State private var selectedCategory: LifeCategory?
    @State private var projectColorHex = PersonalTaskProjectStyle.defaultColorHex
    @State private var projectSymbolName = PersonalTaskProjectStyle.defaultSymbolName

    init(
        kind: PersonalTaskKind,
        fallbackCategories: [LifeCategory],
        onCancel: @escaping () -> Void,
        onSave: @escaping (String, String, Date?, String?, String?, String?) -> Void
    ) {
        self.kind = kind
        self.fallbackCategories = fallbackCategories
        self.onCancel = onCancel
        self.onSave = onSave
        _selectedCategory = State(initialValue: Self.defaultGrowthCategory(in: fallbackCategories))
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
        .navigationTitle("Add \(kind.displayName)")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    onCancel()
                    dismiss()
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    onSave(
                        trimmedTitle,
                        trimmedNote,
                        selectedTargetDate,
                        selectedCategoryName,
                        selectedProjectColorHex,
                        selectedProjectSymbolName
                    )
                    dismiss()
                }
                .disabled(trimmedTitle.isEmpty)
            }
        }
        .onAppear {
            isTitleFocused = true
        }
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

    private var selectedTargetDate: Date? {
        supportsTargetDate && hasTargetDate ? targetDate : nil
    }

    private var selectedCategoryName: String? {
        guard kind == .growth else {
            return nil
        }

        return selectedCategory?.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var selectedProjectColorHex: String? {
        kind == .project ? projectColorHex : nil
    }

    private var selectedProjectSymbolName: String? {
        kind == .project ? projectSymbolName : nil
    }

    private static func defaultGrowthCategory(in categories: [LifeCategory]) -> LifeCategory? {
        categories.first {
            $0.name.localizedCaseInsensitiveCompare("Study") == .orderedSame
        } ?? categories.first
    }
}

struct PersonalTaskProjectVisualPicker: View {
    @Binding var colorHex: String
    @Binding var symbolName: String

    @State private var isShowingSymbolPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Project Style")
                    .font(AppTypography.text(.subheadline, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    isShowingSymbolPicker = true
                } label: {
                    Image(systemName: symbolName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(PersonalTaskProjectStyle.color(for: colorHex))
                        .frame(width: 34, height: 34)
                        .background(
                            Circle()
                                .fill(PersonalTaskProjectStyle.color(for: colorHex).opacity(0.14))
                        )
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Change project symbol")
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 36), spacing: 10)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(PersonalTaskProjectStyle.colorOptions, id: \.self) { option in
                    Button {
                        colorHex = option
                    } label: {
                        Circle()
                            .fill(PersonalTaskProjectStyle.color(for: option))
                            .frame(width: 26, height: 26)
                            .overlay {
                                Circle()
                                    .stroke(
                                        colorHex == option ? Color.primary.opacity(0.7) : Color.clear,
                                        lineWidth: 2
                                    )
                            }
                            .padding(4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Project color")
                }
            }
        }
        .sheet(isPresented: $isShowingSymbolPicker) {
            NavigationStack {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 48), spacing: 14)],
                        spacing: 14
                    ) {
                        ForEach(PersonalTaskProjectStyle.symbolOptions, id: \.self) { option in
                            Button {
                                symbolName = option
                                isShowingSymbolPicker = false
                            } label: {
                                Image(systemName: option)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(
                                        symbolName == option
                                            ? PersonalTaskProjectStyle.color(for: colorHex)
                                            : .primary
                                    )
                                    .frame(width: 44, height: 44)
                                    .background(
                                        Circle()
                                            .fill(
                                                symbolName == option
                                                    ? PersonalTaskProjectStyle.color(for: colorHex).opacity(0.16)
                                                    : Color.secondary.opacity(0.10)
                                            )
                                    )
                                    .overlay {
                                        Circle()
                                            .stroke(
                                                symbolName == option
                                                    ? PersonalTaskProjectStyle.color(for: colorHex)
                                                    : Color.clear,
                                                lineWidth: 2
                                            )
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(option)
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
    }
}
