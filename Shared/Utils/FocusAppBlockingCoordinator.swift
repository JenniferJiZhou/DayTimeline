import Foundation

#if os(iOS)
import FamilyControls
import ManagedSettings

enum FocusAppBlockingPreferences {
    static let enabledKey = "dayTimeline.focusAppBlocking.enabled"
    static let pauseBehaviorKey = "dayTimeline.focusAppBlocking.pauseBehavior"
    static let selectionKey = "dayTimeline.focusAppBlocking.selection"

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var pauseBehavior: FocusPauseBlockingBehavior {
        get {
            guard let rawValue = UserDefaults.standard.string(forKey: pauseBehaviorKey) else {
                return .unblock
            }
            return FocusPauseBlockingBehavior(rawValue: rawValue) ?? .unblock
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: pauseBehaviorKey) }
    }

    static var selection: FamilyActivitySelection {
        get {
            guard let data = UserDefaults.standard.data(forKey: selectionKey),
                  let selection = try? PropertyListDecoder().decode(
                    FamilyActivitySelection.self,
                    from: data
                  )
            else {
                return FamilyActivitySelection()
            }
            return selection
        }
        set {
            guard let data = try? PropertyListEncoder().encode(newValue) else {
                UserDefaults.standard.removeObject(forKey: selectionKey)
                return
            }
            UserDefaults.standard.set(data, forKey: selectionKey)
        }
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: enabledKey)
        UserDefaults.standard.removeObject(forKey: pauseBehaviorKey)
        UserDefaults.standard.removeObject(forKey: selectionKey)
    }
}

extension Notification.Name {
    static let focusAppBlockingPreferencesChanged = Notification.Name(
        "DayTimeline.focusAppBlockingPreferencesChanged"
    )
}

@MainActor
enum FocusAppBlockingCoordinator {
    private static let store = ManagedSettingsStore(
        named: ManagedSettingsStore.Name("DayTimeline.Focus")
    )

    static var isAuthorized: Bool {
        switch AuthorizationCenter.shared.authorizationStatus {
        case .approved, .approvedWithDataAccess:
            true
        case .denied, .notDetermined:
            false
        @unknown default:
            false
        }
    }

    static func reconcile(timer: PersistedActiveTimer?, now: Date = Date()) {
        let decision = FocusAppBlockingPolicy.decision(
            timerKind: timer?.mode,
            timerState: timer?.focusState,
            isEnabled: FocusAppBlockingPreferences.isEnabled,
            pauseBehavior: FocusAppBlockingPreferences.pauseBehavior,
            isAuthorized: isAuthorized
        )

        switch decision {
        case .shield:
            store.shield.applicationCategories = .all(
                except: FocusAppBlockingPreferences.selection.applicationTokens
            )
        case .clear:
            store.clearAllSettings()
        }

        reconcileCompletionNotification(for: timer, now: now)
    }

    static func clear() {
        store.clearAllSettings()
    }

    private static func reconcileCompletionNotification(
        for timer: PersistedActiveTimer?,
        now: Date
    ) {
        guard let timer,
              timer.mode == .focus,
              timer.focusMode == .countdown,
              timer.focusState == .running,
              FocusAppBlockingPreferences.isEnabled,
              let remainingSeconds = timer.remainingSeconds(at: now),
              remainingSeconds > 0
        else {
            LocalNotificationService.cancelFocusTimerCompletionNotifications()
            return
        }

        let endDate = now.addingTimeInterval(remainingSeconds)
        Task {
            await LocalNotificationService.replaceFocusTimerCompletionNotification(
                title: CategoryNameFormatting.title(timer.title, categoryName: timer.categoryName),
                at: endDate
            )
        }
    }
}
#endif
