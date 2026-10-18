import CoreData
import SwiftData
import SwiftUI

/// The Habits surface in Tasks. It builds its own HabitStore from the shared
/// container and refreshes itself on appear, on returning to the foreground,
/// and after a successful iCloud import.
struct HabitsView: View {
    let timeContext: CalendarTimeContext

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: HabitStore?
    @State private var scrollToTodayToken = 0
    @State private var yearTitle = ""
    @State private var remoteRefreshTask: Task<Void, Never>?
    @State private var isShowingManager = false
    @State private var newHabitForm: HabitFormTarget?

    private var today: HabitDay {
        HabitDatePolicy.day(
            containing: timeContext.dayStart,
            timeZone: TimeZone(identifier: timeContext.timeZoneIdentifier) ?? .current
        )
    }

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                Color.clear
            }
        }
        .onAppear(perform: appear)
        .onDisappear {
            remoteRefreshTask?.cancel()
            remoteRefreshTask = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store?.refresh() }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSPersistentCloudKitContainer.eventChangedNotification
            )
        ) { notification in
            guard let event = notification.userInfo?[
                NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            ] as? NSPersistentCloudKitContainer.Event,
                event.type == .import,
                event.endDate != nil,
                event.succeeded
            else {
                return
            }
            scheduleRemoteRefresh()
        }
    }

    @ViewBuilder
    private func content(_ store: HabitStore) -> some View {
        Group {
            if store.hasLoaded && store.activeHabits.isEmpty {
                emptyState(store)
            } else {
                table(store)
            }
        }
        .sheet(isPresented: $isShowingManager) {
            HabitEditor(store: store)
        }
        .sheet(item: $newHabitForm) { target in
            HabitFormView(store: store, target: target)
        }
    }

    /// No habits yet: one line on what this is for and a way to start. No samples are created.
    private func emptyState(_ store: HabitStore) -> some View {
        VStack(spacing: 14) {
            Text("Track daily habits: add one, then tap a day to check it in.")
                .font(AppTypography.text(.body))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                newHabitForm = .create
            } label: {
                Label("New Habit", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            if !store.archivedHabits.isEmpty {
                Button("Manage") { isShowingManager = true }
                    .buttonStyle(.bordered)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func table(_ store: HabitStore) -> some View {
        VStack(spacing: 0) {
            toolbar(store)
            HabitGridView(
                store: store,
                today: today,
                scrollToTodayToken: scrollToTodayToken,
                onExtendBackward: {
                    guard let window = store.window else { return }
                    store.load(window: HabitDatePolicy.extendedBackward(window))
                },
                onExtendForward: {
                    guard let window = store.window else { return }
                    store.load(window: HabitDatePolicy.extendedForward(window))
                },
                onVisibleDaysChange: { first, last in
                    let title = HabitDatePolicy.yearRangeTitle(first: first, last: last)
                    if title != yearTitle { yearTitle = title }
                }
            )
            .overlay(alignment: .bottom) { errorBanner(store) }
        }
    }

    private func toolbar(_ store: HabitStore) -> some View {
        HStack(spacing: 12) {
            Text(yearTitle)
                .font(AppTypography.text(.headline, weight: .semibold))
                .monospacedDigit()
                .accessibilityLabel(yearTitle.isEmpty ? "" : "Showing \(yearTitle)")
            Spacer()
            Button("Today", action: returnToToday)
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button {
                newHabitForm = .create
            } label: {
                Label("New Habit", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button("Manage") { isShowingManager = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func errorBanner(_ store: HabitStore) -> some View {
        if let message = store.lastError?.errorDescription {
            HStack(spacing: 10) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(AppTypography.text(.callout))
                    .foregroundStyle(.red)
                Spacer(minLength: 0)
                Button("OK") { store.clearError() }
                    .controlSize(.small)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(12)
        }
    }

    private func appear() {
        let store = store ?? HabitStore(modelContainer: modelContext.container)
        self.store = store
        returnToToday()
    }

    /// Back to the window around today, scrolled to today's row.
    private func returnToToday() {
        guard let store else { return }
        let window = HabitDatePolicy.initialWindow(today: today)
        if store.window != window || !store.hasLoaded {
            store.load(window: window)
        } else {
            store.refresh()
        }
        yearTitle = HabitDatePolicy.yearRangeTitle(first: today, last: today)
        scrollToTodayToken &+= 1
    }

    /// Several import notifications in a row become one refresh.
    private func scheduleRemoteRefresh() {
        remoteRefreshTask?.cancel()
        remoteRefreshTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            store?.refresh()
        }
    }
}
