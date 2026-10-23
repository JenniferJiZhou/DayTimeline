import SwiftData
import SwiftUI

/// Edits one check-in. Size and note are a draft until Save; Cancel or
/// dismissing leaves the record as it was.
struct HabitEntryEditor: View {
    let store: HabitStore
    let habit: HabitSnapshot
    let entry: HabitEntrySnapshot

    @Environment(\.dismiss) private var dismiss
    @State private var dotSize: HabitDotSize
    @State private var isCompleted: Bool
    @State private var note: String
    @State private var errorMessage: String?
    @State private var isConfirmingRemove = false
    @State private var isEditingNote = false
    @FocusState private var isNoteFocused: Bool

    init(store: HabitStore, habit: HabitSnapshot, entry: HabitEntrySnapshot) {
        self.store = store
        self.habit = habit
        self.entry = entry
        _dotSize = State(initialValue: entry.dotSize)
        _isCompleted = State(initialValue: entry.isCompleted)
        _note = State(initialValue: entry.note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(habit.title)
                    .font(AppTypography.text(.headline, weight: .semibold))
                    .lineLimit(2)
                Text(HabitDatePolicy.fullTitle(entry.day))
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)
            }

            Picker("Status", selection: $isCompleted) {
                Text("Completed").tag(true)
                Text("Not completed").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Completion status")

            Group {
                if isCompleted {
                    sizePicker
                } else {
                    HabitIncompleteMark(hasNote: !trimmedNote.isEmpty)
                }
            }
            .frame(height: 48)

            noteInput

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Remove Check-in", role: .destructive, action: requestRemove)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
        .alert("Remove this check-in?", isPresented: $isConfirmingRemove) {
            Button("Remove", role: .destructive, action: remove)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its note will be removed too.")
        }
    }

    private var noteInput: some View {
        Group {
            if isEditingNote {
                // Match the multiline note field in EditActualSessionView.
                TextField(isNoteFocused ? "" : "Note", text: $note, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...6)
                    .focused($isNoteFocused)
            } else {
                Button {
                    isEditingNote = true
                } label: {
                    Text(note.isEmpty ? "Note" : note)
                        .foregroundStyle(note.isEmpty ? .tertiary : .primary)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.secondary.opacity(0.2))
                                .allowsHitTesting(false)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(note)
            }
        }
        .frame(minHeight: 72, maxHeight: 140)
        .accessibilityLabel("Note")
        .task(id: isEditingNote) {
            guard isEditingNote else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            isNoteFocused = true
        }
    }

    private var sizePicker: some View {
        HStack(spacing: 8) {
            ForEach(HabitDotSize.allCases, id: \.self) { size in
                Button {
                    dotSize = size
                } label: {
                    HabitDotView(
                        size: size,
                        color: Color(habitHex: habit.colorHex),
                        hasNote: !trimmedNote.isEmpty
                    )
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                    .background {
                        if size == dotSize {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(.quaternary.opacity(0.6))
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(size.title)
                .accessibilityAddTraits(size == dotSize ? .isSelected : [])
            }
        }
    }

    private var trimmedNote: String {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        do {
            try store.saveEntry(habitID: habit.id, day: entry.day, dotSize: dotSize, note: note, isCompleted: isCompleted)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Only a saved note is lost by removing, so only then is a confirmation needed.
    private func requestRemove() {
        if entry.hasNote {
            isConfirmingRemove = true
        } else {
            remove()
        }
    }

    private func remove() {
        do {
            try store.cancelCheckIn(habitID: habit.id, day: entry.day)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension HabitDotSize {
    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }
}

/// iPhone (compact width) gets a medium-height sheet; iPad and Mac get a
/// popover anchored on the cell this is attached to.
struct HabitEntryEditorPresentation<Editor: View>: ViewModifier {
    @Binding var isPresented: Bool
    @ViewBuilder let editor: () -> Editor

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    func body(content: Content) -> some View {
        if usesSheet {
            content.sheet(isPresented: $isPresented) {
                editor()
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
        } else {
            content.popover(isPresented: $isPresented, arrowEdge: .bottom) {
                editor()
            }
        }
    }

    private var usesSheet: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }
}

extension View {
    func habitEntryEditor<Editor: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder editor: @escaping () -> Editor
    ) -> some View {
        modifier(HabitEntryEditorPresentation(isPresented: isPresented, editor: editor))
    }
}

#Preview("Check-in editor") {
    let schema = Schema([PersistedHabit.self, PersistedHabitEntry.self])
    let container = try! ModelContainer(
        for: schema,
        configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
    )
    let store = HabitStore(modelContainer: container)
    let habit = try! store.createHabit(title: "Read")
    try! store.saveEntry(habitID: habit.id, day: store.today, dotSize: .large, note: "20 pages")
    store.load(window: HabitDatePolicy.initialWindow(today: store.today))
    return HabitEntryEditor(
        store: store,
        habit: habit,
        entry: store.completedEntry(habitID: habit.id, day: store.today)!
    )
}
