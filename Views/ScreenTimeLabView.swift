import SwiftUI

#if os(iOS)
import DeviceActivity
import FamilyControls
#endif

struct ScreenTimeLabView: View {
    @Environment(\.dismiss) private var dismiss

    #if os(iOS)
    @State private var authorizationStatus: AuthorizationStatus = .notDetermined
    @State private var selection = FocusAppBlockingPreferences.selection
    @State private var isShowingActivityPicker = false
    @State private var isRequestingAuthorization = false
    @State private var authorizationErrorMessage: String?
    @State private var reminderSelection = ScreenTimeContinuousUsePreferences.selection
    @State private var isShowingReminderActivityPicker = false
    @State private var isContinuousUseEnabled = ScreenTimeContinuousUsePreferences.isEnabled
    @State private var reminderTargetMinutes = ScreenTimeContinuousUsePreferences.targetMinutes
    @State private var reminderGraceMinutes = ScreenTimeContinuousUsePreferences.graceMinutes
    @State private var continuousUseErrorMessage: String?
    @State private var pendingReminderEnableAfterPicker = false
    @AppStorage(FocusAppBlockingPreferences.enabledKey)
    private var isBlockingEnabled = false
    @AppStorage(FocusAppBlockingPreferences.pauseBehaviorKey)
    private var pauseBehaviorRawValue = FocusPauseBlockingBehavior.unblock.rawValue
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                #if os(iOS)
                blockingSection
                authorizationSection
                continuousUseSection
                selectionSection
                if hasScreenTimeAuthorization {
                    todayReportSection
                }
                privacySection
                #else
                unavailableSection
                #endif
            }
            .padding(20)
        }
        .scrollIndicators(.visible)
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle("Screen Time")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") {
                    dismiss()
                }
            }
        }
        #if os(iOS)
        .familyActivityPicker(
            isPresented: $isShowingActivityPicker,
            selection: $selection
        )
        .familyActivityPicker(
            isPresented: $isShowingReminderActivityPicker,
            selection: $reminderSelection
        )
        .onAppear {
            selection = FocusAppBlockingPreferences.selection
            reminderSelection = ScreenTimeContinuousUsePreferences.selection
            isContinuousUseEnabled = ScreenTimeContinuousUsePreferences.isEnabled
            reminderTargetMinutes = ScreenTimeContinuousUsePreferences.targetMinutes
            reminderGraceMinutes = ScreenTimeContinuousUsePreferences.graceMinutes
            refreshAuthorizationStatus()
        }
        .onChange(of: isShowingActivityPicker) { _, isPresented in
            if !isPresented {
                FocusAppBlockingPreferences.selection = selection
                notifyPreferencesChanged()
                refreshAuthorizationStatus()
            }
        }
        .onChange(of: isShowingReminderActivityPicker) { _, isPresented in
            guard !isPresented else { return }
            ScreenTimeContinuousUsePreferences.selection = reminderSelection
            if pendingReminderEnableAfterPicker {
                pendingReminderEnableAfterPicker = false
                Task { await enableContinuousUseReminder() }
            } else if isContinuousUseEnabled {
                reconcileContinuousUseReminder()
            }
        }
        #endif
    }

    #if os(iOS)
    private var blockingSection: some View {
        labSection("Focus Protection") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Block Other Apps During Focus", isOn: blockingToggleBinding)

                Text("Only Focus timers use this setting. Regular timers never block apps.")
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)

                Picker("While Paused", selection: $pauseBehaviorRawValue) {
                    ForEach(FocusPauseBlockingBehavior.allCases) { behavior in
                        Text(behavior.title).tag(behavior.rawValue)
                    }
                }
                .onChange(of: pauseBehaviorRawValue) { _, _ in
                    notifyPreferencesChanged()
                }

                if isBlockingEnabled && selection.applicationTokens.isEmpty {
                    Label(
                        "Strict mode: only DayTimeline will remain available.",
                        systemImage: "lock.shield"
                    )
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var authorizationSection: some View {
        labSection("Authorization") {
            VStack(alignment: .leading, spacing: 12) {
                Label(authorizationTitle, systemImage: authorizationIconName)
                    .font(AppTypography.text(.headline))
                    .foregroundStyle(authorizationColor)

                Text(authorizationDescription)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let authorizationErrorMessage {
                    Text(authorizationErrorMessage)
                        .font(AppTypography.text(.footnote))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    requestAuthorization()
                } label: {
                    if isRequestingAuthorization {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Text(hasScreenTimeAuthorization ? "Check Authorization Again" : "Request Screen Time Access")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRequestingAuthorization)
            }
        }
    }

    private var continuousUseSection: some View {
        labSection("Continuous Use Reminder") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(
                    "Enable Continuous Use Reminder",
                    isOn: continuousUseToggleBinding
                )

                Text("Choose Xiaohongshu and WeChat as individual apps. Their usage is combined; app categories are not included.")
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                selectionCount(
                    "Reminder Apps",
                    count: reminderSelection.applicationTokens.count
                )

                Button("Choose Reminder Apps") {
                    continuousUseErrorMessage = nil
                    isShowingReminderActivityPicker = true
                }
                .buttonStyle(.bordered)
                .disabled(!hasScreenTimeAuthorization)

                Stepper(
                    "Usage target: \(reminderTargetMinutes) min",
                    value: $reminderTargetMinutes,
                    in: ScreenTimeContinuousUsePolicy.targetRange,
                    step: 5
                )
                .onChange(of: reminderTargetMinutes) { _, newValue in
                    ScreenTimeContinuousUsePreferences.targetMinutes = newValue
                    if isContinuousUseEnabled {
                        reconcileContinuousUseReminder()
                    }
                }

                Stepper(
                    "Grace time: \(reminderGraceMinutes) min",
                    value: $reminderGraceMinutes,
                    in: ScreenTimeContinuousUsePolicy.graceRange
                )
                .onChange(of: reminderGraceMinutes) { _, newValue in
                    ScreenTimeContinuousUsePreferences.graceMinutes = newValue
                    if isContinuousUseEnabled {
                        reconcileContinuousUseReminder()
                    }
                }

                Text("You'll be reminded after about \(reminderTargetMinutes) minutes of selected-app use inside a \(reminderTargetMinutes + reminderGraceMinutes)-minute window.")
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let continuousUseErrorMessage {
                    Text(continuousUseErrorMessage)
                        .font(AppTypography.text(.footnote))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var selectionSection: some View {
        labSection("Allowed Apps") {
            VStack(alignment: .leading, spacing: 12) {
                Text("Choose individual apps that may still open during a Focus timer.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                selectionCount("Allowed Apps", count: selection.applicationTokens.count)

                Button("Choose Allowed Apps") {
                    authorizationErrorMessage = nil
                    isShowingActivityPicker = true
                }
                .buttonStyle(.bordered)
                .disabled(!hasScreenTimeAuthorization)

                if !hasScreenTimeAuthorization {
                    Text("Approve Screen Time access before opening the picker.")
                        .font(AppTypography.text(.footnote))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var privacySection: some View {
        labSection("How It Works") {
            VStack(alignment: .leading, spacing: 8) {
                labBullet("Blocking starts only while a Focus timer is running.")
                labBullet("By default, pausing temporarily unblocks other apps.")
                labBullet("After a background countdown ends, open DayTimeline to release the block.")
                labBullet("Continuous-use reminders combine activity from the individually selected reminder apps.")
                labBullet("Apple reports usage thresholds rather than exact app-switch times, so the target-plus-grace window is approximate.")
                labBullet("Apple represents selected apps with privacy-preserving tokens, not readable app names.")
            }
        }
    }

    private var todayReportSection: some View {
        labSection("Today's Screen Time") {
            DeviceActivityReport(
                .screenTimeLabTotal,
                filter: todayActivityFilter
            )
            .frame(minHeight: 1940)
        }
    }

    private var todayActivityFilter: DeviceActivityFilter {
        let calendar = Calendar.current
        let interval = DateInterval(
            start: calendar.startOfDay(for: Date()),
            end: Date()
        )

        return DeviceActivityFilter(
            segment: .hourly(during: interval),
            devices: .init([.iPhone])
        )
    }

    private func selectionCount(_ title: String, count: Int) -> some View {
        VStack(spacing: 3) {
            Text("\(count)")
                .font(AppTypography.number(.title3, weight: .semibold))
                .monospacedDigit()
            Text(title)
                .font(AppTypography.text(.caption))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private var authorizationTitle: String {
        switch authorizationStatus {
        case .approved, .approvedWithDataAccess:
            "Screen Time Access Approved"
        case .denied:
            "Screen Time Access Denied"
        case .notDetermined:
            "Screen Time Access Not Requested"
        @unknown default:
            "Screen Time Access Unknown"
        }
    }

    private var authorizationDescription: String {
        switch authorizationStatus {
        case .approved:
            "This device has authorized DayTimeline to use Family Controls for an individual account."
        case .approvedWithDataAccess:
            "This device has authorized DayTimeline to use Family Controls and access Screen Time usage data."
        case .denied:
            "Access was denied. You may need to review Screen Time permissions in Settings before trying again."
        case .notDetermined:
            "Request access on this iPhone to enable Apple's app and category picker."
        @unknown default:
            "The current authorization state is unavailable."
        }
    }

    private var authorizationIconName: String {
        switch authorizationStatus {
        case .approved, .approvedWithDataAccess:
            "checkmark.circle.fill"
        case .denied:
            "xmark.circle.fill"
        case .notDetermined:
            "questionmark.circle"
        @unknown default:
            "exclamationmark.circle"
        }
    }

    private var authorizationColor: Color {
        switch authorizationStatus {
        case .approved, .approvedWithDataAccess:
            .green
        case .denied:
            .red
        case .notDetermined:
            .secondary
        @unknown default:
            .orange
        }
    }

    private func refreshAuthorizationStatus() {
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
        if !hasScreenTimeAuthorization && isBlockingEnabled {
            isBlockingEnabled = false
            FocusAppBlockingCoordinator.clear()
            notifyPreferencesChanged()
        }
        if !hasScreenTimeAuthorization && isContinuousUseEnabled {
            isContinuousUseEnabled = false
            ScreenTimeContinuousUseCoordinator.stop()
            LocalNotificationService.cancelContinuousUseReminderNotifications()
        }
    }

    private var hasScreenTimeAuthorization: Bool {
        switch authorizationStatus {
        case .approved, .approvedWithDataAccess:
            true
        case .denied, .notDetermined:
            false
        @unknown default:
            false
        }
    }

    private var blockingToggleBinding: Binding<Bool> {
        Binding {
            isBlockingEnabled
        } set: { newValue in
            if !newValue {
                isBlockingEnabled = false
                FocusAppBlockingCoordinator.clear()
                notifyPreferencesChanged()
            } else if hasScreenTimeAuthorization {
                isBlockingEnabled = true
                notifyPreferencesChanged()
            } else {
                requestAuthorization(enableBlockingAfterApproval: true)
            }
        }
    }

    private var continuousUseToggleBinding: Binding<Bool> {
        Binding {
            isContinuousUseEnabled
        } set: { newValue in
            if newValue {
                beginEnablingContinuousUseReminder()
            } else {
                pendingReminderEnableAfterPicker = false
                isContinuousUseEnabled = false
                ScreenTimeContinuousUseCoordinator.stop()
                LocalNotificationService.cancelContinuousUseReminderNotifications()
                continuousUseErrorMessage = nil
            }
        }
    }

    private func beginEnablingContinuousUseReminder() {
        continuousUseErrorMessage = nil

        guard hasScreenTimeAuthorization else {
            isRequestingAuthorization = true
            Task {
                do {
                    try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                } catch {
                    continuousUseErrorMessage = error.localizedDescription
                }
                refreshAuthorizationStatus()
                isRequestingAuthorization = false
                if hasScreenTimeAuthorization {
                    await enableContinuousUseReminder()
                }
            }
            return
        }

        Task { await enableContinuousUseReminder() }
    }

    private func enableContinuousUseReminder() async {
        guard !reminderSelection.applicationTokens.isEmpty else {
            isContinuousUseEnabled = false
            pendingReminderEnableAfterPicker = true
            continuousUseErrorMessage = "Choose Xiaohongshu and WeChat before enabling the reminder."
            isShowingReminderActivityPicker = true
            return
        }

        guard await LocalNotificationService.requestAuthorizationIfNeeded() else {
            isContinuousUseEnabled = false
            continuousUseErrorMessage = "Allow notifications in iOS Settings to receive continuous-use reminders."
            return
        }

        ScreenTimeContinuousUsePreferences.selection = reminderSelection
        ScreenTimeContinuousUsePreferences.targetMinutes = reminderTargetMinutes
        ScreenTimeContinuousUsePreferences.graceMinutes = reminderGraceMinutes
        ScreenTimeContinuousUsePreferences.isEnabled = true
        isContinuousUseEnabled = true
        reconcileContinuousUseReminder()
    }

    private func reconcileContinuousUseReminder() {
        continuousUseErrorMessage = ScreenTimeContinuousUseCoordinator.reconcile()
        isContinuousUseEnabled = ScreenTimeContinuousUsePreferences.isEnabled
    }

    private func requestAuthorization(enableBlockingAfterApproval: Bool = false) {
        authorizationErrorMessage = nil
        isRequestingAuthorization = true

        Task {
            do {
                try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            } catch {
                authorizationErrorMessage = error.localizedDescription
            }

            refreshAuthorizationStatus()
            if enableBlockingAfterApproval && hasScreenTimeAuthorization {
                isBlockingEnabled = true
                notifyPreferencesChanged()
            }
            isRequestingAuthorization = false
        }
    }

    private func notifyPreferencesChanged() {
        NotificationCenter.default.post(name: .focusAppBlockingPreferencesChanged, object: nil)
    }
    #else
    private var unavailableSection: some View {
        labSection("iPhone Required") {
            VStack(alignment: .leading, spacing: 10) {
                Label("Screen Time Lab runs on iPhone", systemImage: "iphone")
                    .font(AppTypography.text(.headline))
                Text("Open this lab in the iPhone app to request Family Controls authorization and choose apps or categories.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    #endif

    private func labSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(AppTypography.text(.headline))

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.secondary.opacity(0.14))
        )
    }

    private func labBullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
            Text(text)
        }
        .font(AppTypography.text(.footnote))
        .foregroundStyle(.secondary)
    }
}

#if os(iOS)
extension DeviceActivityReport.Context {
    static let screenTimeLabTotal = Self("Screen Time Lab Total")
    static let dayTimelineScreenTimeRail = Self("Day Timeline Screen Time Rail")
}
#endif
