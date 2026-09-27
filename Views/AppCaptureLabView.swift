#if os(iOS)
import SwiftData
import SwiftUI

struct AppCaptureLabView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: CalendarStore

    @Query(sort: \PersistedPendingAppSession.startAt, order: .reverse)
    private var sessions: [PersistedPendingAppSession]

    @Query(sort: \PersistedAppCaptureEvent.occurredAt, order: .reverse)
    private var events: [PersistedAppCaptureEvent]

    @State private var selectedCategoryID: UUID?
    @State private var showDiscarded = false
    @State private var editingSession: PersistedPendingAppSession?
    @State private var isShowingBatchConfirmation = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                summarySection
                confirmationSection
                sessionsSection
                eventsSection
                boundarySection
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("App Capture Lab")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    dismiss()
                }
            }
        }
        .onAppear {
            chooseInitialCategoryIfNeeded()
        }
        .confirmationDialog(
            "Add \(readySessions.count) Sessions to Timeline?",
            isPresented: $isShowingBatchConfirmation,
            titleVisibility: .visible
        ) {
            Button("Confirm All Ready") {
                confirmAllReady()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Each Ready capture will become a normal Actual Session in the selected category.")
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

    private var summarySection: some View {
        labSection("Capture Status") {
            HStack(spacing: 10) {
                statusMetric(
                    title: "Ready",
                    count: sessions.count { $0.state == .ready },
                    color: .green
                )
                statusMetric(
                    title: "Open",
                    count: sessions.count { $0.state == .open },
                    color: .blue
                )
                statusMetric(
                    title: "Review",
                    count: sessions.count { $0.state == .needsReview },
                    color: .orange
                )
            }

            Text("Captured locally from Shortcuts automations.")
                .font(AppTypography.text(.footnote))
                .foregroundStyle(.secondary)
        }
    }

    private var sessionsSection: some View {
        labSection("Pending Sessions") {
            if visibleSessions.isEmpty {
                emptyRow(
                    title: "No pending sessions yet",
                    detail: "Open and close a configured app to create one."
                )
            } else {
                ForEach(visibleSessions) { session in
                    sessionRow(session)

                    if session.id != visibleSessions.last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    private var confirmationSection: some View {
        labSection("Confirmation") {
            Picker("Timeline Category", selection: $selectedCategoryID) {
                Text("Choose a category").tag(UUID?.none)
                ForEach(store.categories.sorted { $0.sortOrder < $1.sortOrder }) { category in
                    Label(category.name, systemImage: category.symbolName)
                        .tag(Optional(category.id))
                }
            }

            Button {
                isShowingBatchConfirmation = true
            } label: {
                Label(
                    "Confirm All Ready (\(readySessions.count))",
                    systemImage: "checkmark.circle.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(readySessions.isEmpty || selectedCategory == nil)

            Toggle("Show discarded test records", isOn: $showDiscarded)
                .font(AppTypography.text(.subheadline))

            Text("Only a confirmation creates normal Timeline data. Open and Review captures are never added automatically.")
                .font(AppTypography.text(.footnote))
                .foregroundStyle(.secondary)
        }
    }

    private var eventsSection: some View {
        labSection("Recent Raw Events") {
            if recentEvents.isEmpty {
                emptyRow(
                    title: "No raw events",
                    detail: "The Shortcuts actions have not written an event yet."
                )
            } else {
                ForEach(recentEvents) { event in
                    eventRow(event)

                    if event.id != recentEvents.last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    private var boundarySection: some View {
        labSection("Lab Boundary") {
            Label("Read-only diagnostics", systemImage: "eye")
                .font(AppTypography.text(.subheadline, weight: .semibold))

            Text("Nothing on this page can confirm, delete, sync, or add a session to Timeline.")
                .font(AppTypography.text(.footnote))
                .foregroundStyle(.secondary)
        }
    }

    private var visibleSessions: [PersistedPendingAppSession] {
        Array(
            sessions
                .filter { session in
                    session.state != .confirmed
                        && (showDiscarded || session.state != .discarded)
                }
                .prefix(30)
        )
    }

    private var readySessions: [PersistedPendingAppSession] {
        sessions.filter { $0.state == .ready && $0.endAt != nil }
    }

    private var selectedCategory: LifeCategory? {
        guard let selectedCategoryID else {
            return nil
        }
        return store.categories.first { $0.id == selectedCategoryID }
    }

    private var recentEvents: [PersistedAppCaptureEvent] {
        Array(events.prefix(30))
    }

    private func statusMetric(title: String, count: Int, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(count, format: .number)
                .font(AppTypography.text(.title2, weight: .bold))
                .foregroundStyle(color)
            Text(title)
                .font(AppTypography.text(.caption))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private func sessionRow(_ session: PersistedPendingAppSession) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: session.symbolNameSnapshot)
                .font(.headline)
                .foregroundStyle(color(named: session.colorNameSnapshot))
                .frame(width: 34, height: 34)
                .background(
                    color(named: session.colorNameSnapshot).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 9)
                )

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(session.titleSnapshot)
                        .font(AppTypography.text(.body, weight: .semibold))
                    Spacer(minLength: 8)
                    stateBadge(session.state)
                }

                Text(timeRange(for: session))
                    .font(AppTypography.text(.subheadline))
                    .foregroundStyle(.secondary)

                if let warning = session.warning {
                    Label(warningTitle(warning), systemImage: "exclamationmark.triangle.fill")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.orange)
                }

                if session.state == .ready || session.state == .needsReview {
                    Button(session.state == .ready ? "Review & Confirm" : "Fix & Confirm") {
                        editingSession = session
                    }
                    .font(AppTypography.text(.caption, weight: .semibold))
                    .buttonStyle(.bordered)
                    .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func eventRow(_ event: PersistedAppCaptureEvent) -> some View {
        HStack(spacing: 12) {
            Image(systemName: event.kind == .opened ? "arrow.up.forward.app" : "arrow.down.right.app")
                .foregroundStyle(event.kind == .opened ? Color.blue : Color.purple)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.titleSnapshot)
                    .font(AppTypography.text(.subheadline, weight: .semibold))
                Text(event.kind == .opened ? "Opened" : "Closed")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(event.occurredAt, format: .dateTime.hour().minute().second())
                    .font(AppTypography.number(.subheadline))
                Text(event.occurredAt, format: .dateTime.month(.abbreviated).day())
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func stateBadge(_ state: PendingAppCaptureState) -> some View {
        let appearance = stateAppearance(state)
        return Text(appearance.title)
            .font(AppTypography.text(.caption2, weight: .bold))
            .foregroundStyle(appearance.color)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(appearance.color.opacity(0.12), in: Capsule())
    }

    private func stateAppearance(_ state: PendingAppCaptureState) -> (title: String, color: Color) {
        switch state {
        case .open:
            ("OPEN", .blue)
        case .ready:
            ("READY", .green)
        case .needsReview:
            ("REVIEW", .orange)
        case .discarded:
            ("DISCARDED", .secondary)
        case .confirmed:
            ("ADDED", .green)
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    errorMessage = nil
                }
            }
        )
    }

    private func chooseInitialCategoryIfNeeded() {
        guard selectedCategory == nil else {
            return
        }

        let capturedCategoryID = readySessions
            .compactMap(\.categoryIdSnapshot)
            .first { id in store.categories.contains(where: { $0.id == id }) }
        selectedCategoryID = capturedCategoryID
            ?? store.categories.first(where: {
                $0.name.compare(
                    AppCaptureDefaults.categoryName,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) == .orderedSame
            })?.id
            ?? store.categories.first(where: { $0.name == "Other" })?.id
            ?? store.categories.sorted(by: { $0.sortOrder < $1.sortOrder }).first?.id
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
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func timeRange(for session: PersistedPendingAppSession) -> String {
        let start = session.startAt.formatted(date: .abbreviated, time: .shortened)
        guard let end = session.endAt else {
            return "\(start) → now"
        }

        let duration = max(0, end.timeIntervalSince(session.startAt))
        return "\(start) → \(end.formatted(date: .omitted, time: .shortened)) · \(durationLabel(duration))"
    }

    private func durationLabel(_ seconds: TimeInterval) -> String {
        let totalSeconds = Int(seconds.rounded())
        let minutes = totalSeconds / 60
        let remainingSeconds = totalSeconds % 60
        if minutes > 0 {
            return "\(minutes)m \(remainingSeconds)s"
        }
        return "\(remainingSeconds)s"
    }

    private func warningTitle(_ warning: AppCaptureWarning) -> String {
        switch warning {
        case .missingStart:
            "Missing opening event"
        case .missingStop:
            "Missing closing event"
        case .nonPositiveDuration:
            "Invalid duration"
        case .belowMinimumDuration:
            "Below minimum duration"
        case .excessiveDuration:
            "Duration needs review"
        }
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

    private func emptyRow(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(AppTypography.text(.subheadline, weight: .semibold))
            Text(detail)
                .font(AppTypography.text(.footnote))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    private func labSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(AppTypography.text(.headline))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct AppCaptureReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: CalendarStore

    let session: PersistedPendingAppSession

    @State private var title: String
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var categoryID: UUID?
    @State private var errorMessage: String?

    init(
        store: CalendarStore,
        session: PersistedPendingAppSession,
        initialCategoryID: UUID?
    ) {
        self.store = store
        self.session = session
        _title = State(initialValue: session.titleSnapshot)
        _startTime = State(initialValue: session.startAt)
        _endTime = State(initialValue: session.endAt ?? session.startAt.addingTimeInterval(60))
        _categoryID = State(initialValue: session.categoryIdSnapshot ?? initialCategoryID)
    }

    var body: some View {
        Form {
            Section("Timeline Session") {
                TextField("Title", text: $title)
                Picker("Life Category", selection: $categoryID) {
                    Text("Choose a category").tag(UUID?.none)
                    ForEach(store.categories.sorted { $0.sortOrder < $1.sortOrder }) { category in
                        Label(category.name, systemImage: category.symbolName)
                            .tag(Optional(category.id))
                    }
                }
                DatePicker(
                    "Start",
                    selection: $startTime,
                    displayedComponents: [.date, .hourAndMinute]
                )
                DatePicker(
                    "End",
                    selection: $endTime,
                    displayedComponents: [.date, .hourAndMinute]
                )
            }

            if let warning = session.warning {
                Section("Capture Warning") {
                    Label(warningText(warning), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            Section {
                Button {
                    confirm()
                } label: {
                    Label("Confirm and Add to Timeline", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .disabled(!canConfirm)
            } footer: {
                Text("This creates one normal Actual Session. Repeating the confirmation cannot create a duplicate.")
            }
        }
        .navigationTitle("Review Capture")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
            }
        }
        .alert("Unable to Confirm", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "Unknown error")
        }
    }

    private var selectedCategory: LifeCategory? {
        guard let categoryID else {
            return nil
        }
        return store.categories.first { $0.id == categoryID }
    }

    private var canConfirm: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && selectedCategory != nil
            && endTime > startTime
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    errorMessage = nil
                }
            }
        )
    }

    private func confirm() {
        guard let selectedCategory else {
            errorMessage = "Choose a Life Category first."
            return
        }

        do {
            try store.confirmAppCaptureSession(
                id: session.id,
                title: title,
                startTime: startTime,
                endTime: endTime,
                category: selectedCategory
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func warningText(_ warning: AppCaptureWarning) -> String {
        switch warning {
        case .missingStart:
            "The opening event is missing. Adjust the start time before confirming."
        case .missingStop:
            "The closing event is missing. Adjust the end time before confirming."
        case .nonPositiveDuration:
            "The captured end time is not later than the start time."
        case .belowMinimumDuration:
            "This capture is shorter than its configured minimum duration."
        case .excessiveDuration:
            "This capture is unusually long. Verify both times before confirming."
        }
    }
}
#endif
