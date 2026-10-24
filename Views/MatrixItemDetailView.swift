import SwiftUI

struct MatrixItemDetailTarget: Identifiable {
    let id: UUID
    let item: MatrixItemSnapshot?
    let rowID: UUID
    let periodID: UUID

    static func create(rowID: UUID, periodID: UUID) -> Self {
        Self(id: UUID(), item: nil, rowID: rowID, periodID: periodID)
    }

    static func edit(_ item: MatrixItemSnapshot, rowID: UUID, periodID: UUID) -> Self {
        Self(id: item.id, item: item, rowID: rowID, periodID: periodID)
    }
}

struct MatrixItemDetailView: View {
    let matrixStore: MatrixStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool

    let target: MatrixItemDetailTarget
    let rowName: String
    let categoryName: String
    let periodTitle: String

    @State private var title: String
    @State private var note: String
    @State private var saveErrorMessage: String?

    init(
        matrixStore: MatrixStore,
        target: MatrixItemDetailTarget,
        rowName: String,
        categoryName: String,
        periodTitle: String
    ) {
        self.matrixStore = matrixStore
        self.target = target
        self.rowName = rowName
        self.categoryName = categoryName
        self.periodTitle = periodTitle
        _title = State(initialValue: target.item?.title ?? "")
        _note = State(initialValue: target.item?.note ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Title", text: $title)
                .textFieldStyle(.roundedBorder)
                .font(AppTypography.text(.title3, weight: .semibold))
                .focused($isTitleFocused)

            VStack(alignment: .leading, spacing: 7) {
                Text("Note")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)
                TextEditor(text: $note)
                    .frame(minHeight: 110)
                    .padding(5)
                    .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                LabeledContent("Row", value: rowName)
                LabeledContent("Category", value: CategoryNameFormatting.displayName(categoryName))
                LabeledContent("Period", value: periodTitle)
            }
            .font(AppTypography.text(.callout))

            if let saveErrorMessage {
                Label(saveErrorMessage, systemImage: "exclamationmark.triangle")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.red)
            }

            Spacer(minLength: 0)
        }
        .padding()
        .frame(minWidth: 380, minHeight: 340)
        .navigationTitle(target.item == nil ? "Add Item" : "Item Details")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(trimmedTitle.isEmpty)
            }
        }
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        do {
            if let item = target.item {
                try matrixStore.updateItem(
                    id: item.id,
                    title: title,
                    note: note,
                    now: .now
                )
            } else {
                try matrixStore.createItem(
                    title: title,
                    note: note,
                    rowID: target.rowID,
                    periodID: target.periodID,
                    now: .now
                )
            }
            dismiss()
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }
}
