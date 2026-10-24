#if os(iOS)
import SwiftData
import SwiftUI

struct AppCaptureInboxView: View {
    let store: CalendarStore
    let onClose: () -> Void

    @Query(sort: \PersistedPendingAppSession.startAt, order: .reverse)
    private var sessions: [PersistedPendingAppSession]

    @State private var selectedCategoryID: UUID?
    @State private var editingSession: PersistedPendingAppSession?
    @State private var isShowingBatchConfirmation = false
    @State private var isShowingReviewDeletion = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                header
                categoryCard
                if !readySessions.isEmpty {
                    confirmAction
                }
                sessionCard
                if !reviewSessions.isEmpty {
                    reviewDeletionAction
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("App Confirm")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Not Now") {
                    StartupPerformance.measure("AppCaptureInbox.close") { onClose() }
                }
            }
        }
        .onAppear {
            StartupPerformance.measure("AppCaptureInbox.appear") {
                chooseInitialCategoryIfNeeded()
            }
        }
        .onChange(of: confirmableStateKey) { _, _ in
            if confirmableSessions.isEmpty {
                onClose()
            }
        }
        .confirmationDialog(
            "Add \(readySessions.count) Sessions to Timeline?",
            isPresented: $isShowingBatchConfirmation,
            titleVisibility: .visible
        ) {
            Button("Confirm and Add") {
                confirmAllReady()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("These captures will become normal Actual Sessions in \(selectedCategory?.displayName ?? "the selected category").")
        }
        .confirmationDialog(
            "Delete \(reviewSessions.count) Review Session\(reviewSessions.count == 1 ? "" : "s")?",
            isPresented: $isShowingReviewDeletion,
            titleVisibility: .visible
        ) {
            Button("Delete Permanently", role: .destructive) {
                deleteAllReviews()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("These captures and their linked raw events will be removed immediately. This cannot be undone.")
        }
        .sheet(item: $editingSession) { session in
            NavigationStack {
                AppCaptureReviewView(
                    store: store,
                    session: session,
                    initialCategoryID: selectedCategoryID
                )
            }
        }
        .alert("Unable to Confirm", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "Unknown error")
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "iphone")
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(.blue)
                .frame(width: 52, height: 52)
                .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))

            VStack(alignment: .leading, spacing: 3) {
                Text("App activity is ready")
                    .font(AppTypography.text(.title3, weight: .semibold))
                Text(summaryText)
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var categoryCard: some View {
        HStack {
            Label("Add to", systemImage: "folder")
                .font(AppTypography.text(.subheadline, weight: .semibold))

            Spacer()

            Picker("Timeline Category", selection: $selectedCategoryID) {
                Text("Choose").tag(UUID?.none)
                ForEach(sortedCategories) { category in
                    Label(category.displayName, systemImage: category.symbolName)
                        .tag(Optional(category.id))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var sessionCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(confirmableSessions.prefix(8).enumerated()), id: \.element.id) { index, session in
                Button {
                    editingSession = session
                } label: {
                    sessionRow(session)
                }
                .buttonStyle(.plain)

                if index < min(confirmableSessions.count, 8) - 1 {
                    Divider().padding(.leading, 62)
                }
            }

            if confirmableSessions.count > 8 {
                Text("\(confirmableSessions.count - 8) more")
                    .font(AppTypography.text(.footnote, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func sessionRow(_ session: PersistedPendingAppSession) -> some View {
        HStack(spacing: 12) {
            Image(systemName: session.symbolNameSnapshot)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(color(named: session.colorNameSnapshot))
                .frame(width: 38, height: 38)
                .background(
                    color(named: session.colorNameSnapshot).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 11)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(session.titleSnapshot)
                    .font(AppTypography.text(.body, weight: .semibold))
                    .lineLimit(1)
                Text(timeRange(for: session))
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(session.state == .ready ? "READY" : "REVIEW")
                .font(AppTypography.text(.caption2, weight: .bold))
                .foregroundStyle(session.state == .ready ? Color.green : Color.orange)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    (session.state == .ready ? Color.green : Color.orange).opacity(0.12),
                    in: Capsule()
                )

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var confirmAction: some View {
        Button {
            isShowingBatchConfirmation = true
        } label: {
            Label(
                "Confirm \(readySessions.count) Ready",
                systemImage: "checkmark.circle.fill"
            )
            .font(AppTypography.text(.headline))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(selectedCategory == nil)
    }

    private var reviewDeletionAction: some View {
        VStack(spacing: 8) {
            Button(role: .destructive) {
                isShowingReviewDeletion = true
            } label: {
                Label(
                    "Delete \(reviewSessions.count) Review",
                    systemImage: "trash"
                )
                .font(AppTypography.text(.headline))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(.red)

            Text("Review captures are also deleted automatically after 12 hours.")
                .font(AppTypography.text(.footnote))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var confirmableSessions: [PersistedPendingAppSession] {
        sessions.filter { $0.state == .ready || $0.state == .needsReview }
    }

    private var readySessions: [PersistedPendingAppSession] {
        confirmableSessions.filter { $0.state == .ready && $0.endAt != nil }
    }

    private var reviewSessions: [PersistedPendingAppSession] {
        confirmableSessions.filter { $0.state == .needsReview }
    }

    private var sortedCategories: [LifeCategory] {
        store.categories.sorted { $0.sortOrder < $1.sortOrder }
    }

    private var selectedCategory: LifeCategory? {
        guard let selectedCategoryID else { return nil }
        return store.categories.first { $0.id == selectedCategoryID }
    }

    private var summaryText: String {
        let ready = readySessions.count
        let review = reviewSessions.count
        if review == 0 {
            return "\(ready) session\(ready == 1 ? "" : "s") waiting for confirmation"
        }
        return "\(ready) ready · \(review) need review"
    }

    private var confirmableStateKey: String {
        confirmableSessions
            .map { "\($0.id.uuidString)|\($0.stateRawValue)|\($0.updatedAt.timeIntervalSinceReferenceDate)" }
            .joined(separator: ";")
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func chooseInitialCategoryIfNeeded() {
        guard selectedCategory == nil else { return }

        selectedCategoryID = readySessions
            .compactMap(\.categoryIdSnapshot)
            .first { id in store.categories.contains(where: { $0.id == id }) }
            ?? store.categories.first(where: {
                $0.name.compare(
                    AppCaptureDefaults.categoryName,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) == .orderedSame
            })?.id
            ?? store.categories.first(where: { $0.name == "Other" })?.id
            ?? sortedCategories.first?.id
    }

    private func confirmAllReady() {
        guard let selectedCategory else {
            errorMessage = "Choose a Timeline category first."
            return
        }

        do {
            try store.confirmReadyAppCaptureSessions(
                ids: Set(readySessions.map(\.id)),
                category: selectedCategory
            )
            if reviewSessions.isEmpty {
                onClose()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteAllReviews() {
        do {
            try store.deleteAppCaptureReviewSessions(
                ids: Set(reviewSessions.map(\.id))
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func timeRange(for session: PersistedPendingAppSession) -> String {
        let start = session.startAt.formatted(date: .abbreviated, time: .shortened)
        guard let end = session.endAt else { return "\(start) → now" }

        let seconds = max(0, Int(end.timeIntervalSince(session.startAt).rounded()))
        let duration = seconds >= 60
            ? "\(seconds / 60)m \(seconds % 60)s"
            : "\(seconds)s"
        return "\(start) → \(end.formatted(date: .omitted, time: .shortened)) · \(duration)"
    }

    private func color(named name: String) -> Color {
        switch name.lowercased() {
        case "red": .red
        case "orange": .orange
        case "yellow": .yellow
        case "green": .green
        case "mint": .mint
        case "teal": .teal
        case "cyan": .cyan
        case "indigo": .indigo
        case "purple": .purple
        case "pink": .pink
        default: .blue
        }
    }
}
#endif
