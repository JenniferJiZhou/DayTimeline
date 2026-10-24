import SwiftData
import SwiftUI

struct PersonalTaskDetailView: View {
    var item: PersistedPersonalTaskItem
    var fallbackCategories: [LifeCategory]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PersistedPersonalTaskProgressEntry.createdAt, order: .reverse)
    private var allProgressEntries: [PersistedPersonalTaskProgressEntry]

    @State private var isShowingEdit = false
    @State private var isShowingDeleteConfirmation = false
    @State private var progressText = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header

                    if !trimmedNote.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Note")
                                .font(AppTypography.text(.caption, weight: .semibold))
                                .foregroundStyle(.secondary)

                            Text(trimmedNote)
                                .font(AppTypography.text(.body))
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }

                    if kind == .project {
                        projectProgressContent
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 40)
                .padding(.bottom, 18)
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity)
            }

            Divider()

            actionBar
        }
        .navigationTitle("")
        .overlay(alignment: .topTrailing) {
            closeButton
                .padding(.top, 12)
                .padding(.trailing, 18)
        }
        .sheet(isPresented: $isShowingEdit) {
            NavigationStack {
                PersonalTaskEditView(
                    item: item,
                    fallbackCategories: fallbackCategories
                )
            }
        }
        .confirmationDialog(
            "Delete this item?",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteItem()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone.")
        }
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel("Close")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: headerSymbolName)
                .font(.title3.weight(.bold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(kindTint)
                .frame(width: 36, height: 36)
                .background(
                    Circle()
                        .fill(kindTint.opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(AppTypography.text(.title2, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)

                if let metadataText {
                    Text(metadataText)
                        .font(AppTypography.text(.subheadline, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(markCompleteTitle) {
                toggleComplete()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var projectProgressContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Add Progress")
                    .font(AppTypography.text(.headline))

                TextField("What did you do?", text: $progressText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...5)

                Button("Add Progress") {
                    addProgress()
                }
                .buttonStyle(.borderedProminent)
                .disabled(trimmedProgressText.isEmpty)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Progress Log")
                    .font(AppTypography.text(.headline))

                if progressEntries.isEmpty {
                    Text("No progress yet")
                        .font(AppTypography.text(.subheadline))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 0) {
                        ForEach(progressEntries, id: \.idValue) { entry in
                            PersonalTaskProgressEntryView(entry: entry)

                            if entry.idValue != progressEntries.last?.idValue {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button("Delete", role: .destructive) {
                isShowingDeleteConfirmation = true
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .tint(.red)

            Spacer(minLength: 12)

            Button("Edit") {
                isShowingEdit = true
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)

            Button(item.isArchived ? "Restore" : "Archive") {
                if item.isArchived {
                    restoreItem()
                } else {
                    archiveItem()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var kind: PersonalTaskKind {
        PersonalTaskKind(rawValue: item.kindRawValue) ?? .project
    }

    private var trimmedNote: String {
        item.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedProgressText: String {
        progressText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var progressEntries: [PersistedPersonalTaskProgressEntry] {
        allProgressEntries.filter { $0.parentTaskIdValue == item.idValue }
    }

    private var markCompleteTitle: String {
        item.isCompleted ? "Mark Incomplete" : "Mark Complete"
    }

    private var metadataText: String? {
        switch kind {
        case .growth:
            var parts: [String] = []
            if let categoryName = item.categoryName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !categoryName.isEmpty {
                parts.append(CategoryNameFormatting.displayName(categoryName))
            }

            if let targetDate = item.targetDate {
                parts.append("Hope to finish by \(compactDate(targetDate))")
            }

            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .lookingForward:
            guard let targetDate = item.targetDate else {
                return nil
            }

            return compactDate(targetDate)
        case .project, .flower:
            return nil
        }
    }

    private var headerSymbolName: String {
        kind == .project ? item.projectSymbolName : kind.symbolName
    }

    private var kindTint: Color {
        switch kind {
        case .project:
            return PersonalTaskProjectStyle.color(for: item.projectColorHex)
        case .flower:
            return PersonalTaskProjectStyle.softFlowerPink
        case .growth:
            return .green
        case .lookingForward:
            return .purple
        }
    }

    private func addProgress() {
        guard !trimmedProgressText.isEmpty else {
            return
        }

        let now = Date()
        modelContext.insert(
            PersistedPersonalTaskProgressEntry(
                parentTaskIdValue: item.idValue,
                text: trimmedProgressText,
                createdAt: now,
                updatedAt: now
            )
        )
        item.updatedAt = now
        progressText = ""
        saveModelChanges()
    }

    private func toggleComplete() {
        let shouldDismissAfterCompletion = !item.isCompleted
        item.isCompleted.toggle()
        item.updatedAt = .now
        saveModelChanges()
        if shouldDismissAfterCompletion {
            dismiss()
        }
    }

    private func archiveItem() {
        item.isArchived = true
        item.updatedAt = .now
        saveModelChanges()
        dismiss()
    }

    private func restoreItem() {
        item.isArchived = false
        item.updatedAt = .now
        saveModelChanges()
        dismiss()
    }

    private func deleteItem() {
        for entry in progressEntries {
            modelContext.delete(entry)
        }

        modelContext.delete(item)
        saveModelChanges()
        dismiss()
    }

    private func saveModelChanges() {
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Unable to save personal task changes: \(error)")
        }
    }

    private func compactDate(_ date: Date) -> String {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let currentYear = calendar.component(.year, from: Date())
        let year = components.year ?? currentYear
        let month = components.month ?? 1
        let day = components.day ?? 1

        if year == currentYear {
            return "\(month)/\(day)"
        }

        return "\(year)/\(month)/\(day)"
    }
}
