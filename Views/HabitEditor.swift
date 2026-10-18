import SwiftUI

/// Manages habits: add, rename, recolor, reorder by dragging, archive, and
/// restore from the Archived section. Habits are never deleted outright.
struct HabitEditor: View {
    let store: HabitStore

    @Environment(\.dismiss) private var dismiss
    @State private var form: HabitFormTarget?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if store.activeHabits.isEmpty {
                        Text("No active habits.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.activeHabits) { habit in
                        Button {
                            form = .edit(habit)
                        } label: {
                            HabitEditorRow(habit: habit)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Archive") { archive(habit) }
                                .tint(.orange)
                        }
                        .contextMenu {
                            Button("Edit") { form = .edit(habit) }
                            Button("Archive") { archive(habit) }
                        }
                    }
                    .onMove(perform: move)
                } header: {
                    Text("Habits")
                } footer: {
                    Text("Drag to reorder. Archived habits keep their history.")
                }

                if !store.archivedHabits.isEmpty {
                    Section("Archived") {
                        ForEach(store.archivedHabits) { habit in
                            HStack {
                                HabitEditorRow(habit: habit)
                                Spacer()
                                Button("Restore") { restore(habit) }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.red)
                }
            }
            #if os(iOS)
            .environment(\.editMode, .constant(.active))
            #endif
            .navigationTitle("Manage Habits")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        form = .create
                    } label: {
                        Label("New Habit", systemImage: "plus")
                    }
                }
            }
            .sheet(item: $form) { target in
                HabitFormView(store: store, target: target)
            }
        }
        .frame(minWidth: 380, minHeight: 420)
    }

    private func move(from source: IndexSet, to destination: Int) {
        run { try store.moveHabit(fromOffsets: source, toOffset: destination) }
    }

    private func archive(_ habit: HabitSnapshot) {
        run { try store.archiveHabit(id: habit.id) }
    }

    private func restore(_ habit: HabitSnapshot) {
        run { try store.restoreHabit(id: habit.id) }
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct HabitEditorRow: View {
    let habit: HabitSnapshot

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(habitHex: habit.colorHex))
                .frame(width: 14, height: 14)
            Text(habit.title)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

enum HabitFormTarget: Identifiable {
    case create
    case edit(HabitSnapshot)

    var id: String {
        switch self {
        case .create: "create"
        case let .edit(habit): habit.id.uuidString
        }
    }
}

/// Name and color for a new or existing habit. Colors may repeat. Changing
/// a habit's color recolors its whole column, history included.
struct HabitFormView: View {
    let store: HabitStore
    let target: HabitFormTarget

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var colorHex: String
    @State private var errorMessage: String?
    @FocusState private var isTitleFocused: Bool

    init(store: HabitStore, target: HabitFormTarget) {
        self.store = store
        self.target = target
        switch target {
        case .create:
            _title = State(initialValue: "")
            _colorHex = State(initialValue: HabitPalette.nextColorHex(usedBy: store.activeHabits.map(\.colorHex)))
        case let .edit(habit):
            _title = State(initialValue: habit.title)
            _colorHex = State(initialValue: habit.colorHex)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $title)
                        .focused($isTitleFocused)
                        .onSubmit(save)
                }

                Section("Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 12) {
                        ForEach(HabitPalette.swatches, id: \.hex) { swatch in
                            swatchButton(swatch)
                        }
                    }
                    .padding(.vertical, 6)
                }

                if case let .edit(habit) = target {
                    Section {
                        Button("Archive Habit") {
                            do {
                                try store.archiveHabit(id: habit.id)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    } footer: {
                        Text("Archived habits leave the table and can be restored from Manage Habits.")
                    }
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isCreating ? "New Habit" : "Edit Habit")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isCreating ? "Add" : "Save", action: save)
                        .disabled(trimmedTitle.isEmpty)
                }
            }
            .onAppear { if isCreating { isTitleFocused = true } }
        }
        .frame(minWidth: 360, minHeight: 360)
    }

    private func swatchButton(_ swatch: HabitColorSwatch) -> some View {
        let isSelected = swatch.hex.caseInsensitiveCompare(colorHex) == .orderedSame
        return Button {
            colorHex = swatch.hex
        } label: {
            Circle()
                .fill(Color(habitHex: swatch.hex))
                .frame(width: 30, height: 30)
                .padding(4)
                .overlay {
                    Circle()
                        .strokeBorder(isSelected ? Color.primary : Color.clear, lineWidth: 2)
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(swatch.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var isCreating: Bool {
        if case .create = target { return true }
        return false
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        guard !trimmedTitle.isEmpty else { return }
        do {
            switch target {
            case .create:
                try store.createHabit(title: title, colorHex: colorHex)
            case let .edit(habit):
                try store.updateHabit(id: habit.id, title: title, colorHex: colorHex)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
