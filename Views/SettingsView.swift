import SwiftUI

struct SettingsView: View {
    let store: CalendarStore
    var onClose: (() -> Void)?

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var isShowingLifeCategoryManager = false
    @State private var isShowingDeadlineCategoryManager = false
    @State private var isShowingCustomAppearance = false
    @State private var isShowingAppearanceLab = false
    @State private var isShowingScreenTimeLab = false
    @State private var isShowingAppCaptureLab = false
    @State private var isShowingResetConfirmation = false
    @AppStorage("dayTimeline.appearance")
    private var appearanceRawValue = AppAppearance.system.rawValue
    @Environment(SyncStatusMonitor.self) private var syncStatus

    var body: some View {
        VStack(spacing: 0) {
            header

            Form {
                Section("Appearance") {
                    Picker("View Mode", selection: $appearanceRawValue) {
                        ForEach(AppAppearance.allCases) { appearance in
                            Text(appearance.displayName)
                                .tag(appearance.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                    Button {
                        isShowingCustomAppearance = true
                    } label: {
                        Label("Custom Appearance", systemImage: "paintpalette")
                            .font(rowFont)
                    }
                    .padding(.vertical, 6)

                    Button {
                        isShowingAppearanceLab = true
                    } label: {
                        Label("Appearance Lab", systemImage: "flask")
                            .font(rowFont)
                    }
                    .padding(.vertical, 6)
                }

                Section("iCloud Sync") {
                    syncStatusRow
                }

                Section("Categories") {
                    Button {
                        isShowingLifeCategoryManager = true
                    } label: {
                        Label("Life Categories", systemImage: "tag")
                            .font(rowFont)
                    }
                    .padding(.vertical, 6)

                    Button {
                        isShowingDeadlineCategoryManager = true
                    } label: {
                        Label("Task Categories", systemImage: "checklist")
                            .font(rowFont)
                    }
                    .padding(.vertical, 6)
                }

                Section("Labs") {
                    #if os(iOS)
                    Button {
                        isShowingAppCaptureLab = true
                    } label: {
                        Label("App Capture Lab", systemImage: "app.badge.checkmark")
                            .font(rowFont)
                    }
                    .padding(.vertical, 6)
                    #endif

                    Button {
                        isShowingScreenTimeLab = true
                    } label: {
                        Label("Screen Time", systemImage: "hourglass")
                            .font(rowFont)
                    }
                    .padding(.vertical, 6)
                }

                Section("Coming Soon") {
                    Label("Apple Calendar Sync: Coming soon", systemImage: "calendar.badge.plus")
                        .font(rowFont)
                        .padding(.vertical, 4)
                    Label("Location / Travel Detection: Coming soon", systemImage: "location")
                        .font(rowFont)
                        .padding(.vertical, 4)
                }

                Section("Danger Zone") {
                    Button(role: .destructive) {
                        isShowingResetConfirmation = true
                    } label: {
                        Label("Erase All Data", systemImage: "trash")
                            .font(rowFont)
                    }
                    .padding(.vertical, 6)
                }
            }
            .formStyle(.grouped)
            .controlSize(.large)
            .scrollContentBackground(.hidden)
        }
        .confirmationDialog(
            "Erase All Data on Every Device?",
            isPresented: $isShowingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Erase Everything", role: .destructive) {
                #if os(iOS)
                FocusAppBlockingCoordinator.clear()
                LocalNotificationService.cancelFocusTimerCompletionNotifications()
                FocusAppBlockingPreferences.reset()
                ScreenTimeContinuousUseCoordinator.stop()
                ScreenTimeContinuousUsePreferences.reset()
                LocalNotificationService.cancelContinuousUseReminderNotifications()
                #endif
                store.eraseAllData()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes all events, sessions, deadlines, timer items, focus items, tasks, progress logs, matrices, and custom categories. The deletion syncs through iCloud, so every device signed in to this account is wiped. This cannot be undone.")
        }
        // These sheets save category edits straight to the model context, and
        // CalendarStore keeps value copies of categories, so reload it on close.
        .sheet(isPresented: $isShowingLifeCategoryManager, onDismiss: { store.refreshFromPersistentStore() }) {
            LifeCategoryManagerView()
        }
        .sheet(isPresented: $isShowingDeadlineCategoryManager, onDismiss: { store.refreshFromPersistentStore() }) {
            DeadlineCategoryManagerView()
        }
        .sheet(isPresented: $isShowingCustomAppearance, onDismiss: { store.refreshFromPersistentStore() }) {
            NavigationStack {
                CustomAppearanceView()
            }
        }
        .sheet(isPresented: $isShowingScreenTimeLab) {
            NavigationStack {
                ScreenTimeLabView()
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $isShowingAppearanceLab) {
            NavigationStack { AppearanceLabView(store: store) }
        }
        #else
        .sheet(isPresented: $isShowingAppearanceLab) {
            NavigationStack { AppearanceLabView(store: store) }
        }
        #endif
        #if os(iOS)
        .sheet(isPresented: $isShowingAppCaptureLab) {
            NavigationStack {
                AppCaptureLabView(store: store)
            }
        }
        #endif
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Text("Settings")
                .font(headerFont)

            Spacer()

            if let onClose {
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .background(
                            Circle()
                                .fill(Color.secondary.opacity(0.12))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Settings")
            }
        }
        .padding(.horizontal, headerHorizontalPadding)
        .padding(.top, headerTopPadding)
        .padding(.bottom, 10)
        .background(.background)
    }

    private var isCompactWidth: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var headerFont: Font {
        isCompactWidth
            ? AppTypography.text(.title, weight: .bold)
            : AppTypography.text(.largeTitle, weight: .bold)
    }

    private var syncStatusRow: some View {
        let summary = syncStatus.summary
        return VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(summary.title)
                    .font(rowFont)
            } icon: {
                Image(systemName: syncStatusSymbol(summary.tone))
                    .foregroundStyle(syncStatusColor(summary.tone))
            }

            Text(summary.detail)
                .font(AppTypography.text(.body))
                .foregroundStyle(.secondary)

            if let date = summary.date, let label = summary.dateLabel {
                Text("\(label) \(date, format: .relative(presentation: .named))")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func syncStatusSymbol(_ tone: SyncStatusPresentation.Tone) -> String {
        switch tone {
        case .ok: "checkmark.icloud"
        case .waiting: "icloud"
        case .warning: "exclamationmark.icloud"
        case .error: "exclamationmark.icloud.fill"
        }
    }

    private func syncStatusColor(_ tone: SyncStatusPresentation.Tone) -> Color {
        switch tone {
        case .ok: .green
        case .waiting: .secondary
        case .warning: .orange
        case .error: .red
        }
    }

    private var rowFont: Font {
        isCompactWidth ? AppTypography.text(.body) : AppTypography.text(.title3)
    }

    private var headerHorizontalPadding: CGFloat {
        isCompactWidth ? 16 : 24
    }

    private var headerTopPadding: CGFloat {
        isCompactWidth ? 12 : 18
    }
}
