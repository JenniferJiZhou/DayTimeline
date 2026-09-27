# Focus App Whitelist Shield Design

## Summary

DayTimeline will optionally block other iPhone apps while a Focus timer is actively running. The feature uses a whitelist: DayTimeline remains available, and the user may choose additional apps that remain available during Focus.

This design deliberately uses app-open release behavior rather than a Device Activity monitor extension. When a Focus countdown reaches zero in the background, DayTimeline sends the completion notification but keeps the shield active. The shield is removed only after the user taps that notification or otherwise opens DayTimeline.

## Goals

- Add an optional "Block Other Apps During Focus" setting on iPhone.
- Let the user choose individual apps that remain available.
- Apply shielding only to Focus timers, never Regular timers.
- Temporarily remove shielding while a Focus timer is paused by default.
- Keep shielding after a background countdown ends until DayTimeline is opened.
- Recover safely from relaunches, stale state, authorization changes, and failed writes.

## Non-goals

- Blocking websites or filtering content inside an allowed browser.
- Blocking during Regular timers.
- Releasing the shield merely because the phone was unlocked.
- Adding a Device Activity monitor extension.
- Customizing the system shield screen in the first version.
- Adding this feature to macOS.

## Existing Foundation

- `Views/ScreenTimeLabView.swift` already requests individual Family Controls authorization and presents `FamilyActivityPicker`.
- The current picker selection is view-local and is not persisted.
- The app and Screen Time report extension already declare the Family Controls entitlement.
- `PersistedActiveTimer` already distinguishes Focus and Regular timers and records running, paused, and completed states.
- `RootView` already observes timer changes and scene activation.
- Focus controls can also be triggered from the Live Activity command path, so shield reconciliation must not depend exclusively on button code in `ActiveTimerView`.

## User Experience

### Settings

The iPhone Settings screen gains a dedicated "Focus App Blocking" entry or section rather than presenting the feature as an experiment.

It contains:

1. A "Block Other Apps During Focus" toggle.
2. Screen Time authorization status and an authorization button when needed.
3. An "Allowed Apps" picker using Apple's privacy-preserving Family Activity picker.
4. A pause behavior choice:
   - "Unblock While Paused" — default.
   - "Keep Blocking While Paused".
5. A short status or error message when authorization is missing or revoked.

Only individual application tokens are used as whitelist exceptions in this version. Category and website tokens are outside this feature's scope. If no allowed apps are selected, the behavior is strict: all shieldable apps except DayTimeline are blocked.

Turning the feature on without authorization first requests authorization. If authorization is denied, the toggle remains off and the timer continues to work normally.

### Timer behavior

- Starting a Focus timer while blocking is enabled applies the shield immediately.
- Starting a Regular timer never changes the shield.
- Pausing Focus removes the shield when the default pause behavior is selected.
- Resuming Focus reapplies the shield.
- If "Keep Blocking While Paused" is selected, pause and resume do not remove the shield.
- Finishing or cancelling Focus before its natural end removes the shield immediately.
- A foreground Focus countdown that reaches zero completes normally and removes the shield because DayTimeline is already open.
- A background Focus countdown schedules a local completion notification. Reaching zero does not itself remove the shield.
- Tapping the completion notification opens DayTimeline. Opening DayTimeline by any other route has the same release behavior.
- On activation, DayTimeline first determines whether an overdue running countdown has naturally completed, persists that completion, and then removes the shield.
- A Focus stopwatch has no natural deadline; it remains shielded until pause, finish, or cancellation according to the selected pause behavior.

## Architecture

### Focus blocking preferences

A small iOS-only preferences model owns:

- Whether Focus blocking is enabled.
- The encoded `FamilyActivitySelection` used to obtain allowed application tokens.
- The pause behavior.

The selection is persisted because Family Controls tokens are opaque but Codable. The model exposes only the settings needed by the UI and shield controller; other screens do not decode or interpret the tokens.

### Focus shield controller

An iOS-only controller wraps a named `ManagedSettingsStore` and exposes four operations:

- `applyAllowedApps(...)`
- `clear()`
- `reconcile(timer, preferences, now)`
- `authorizationDidChange(...)`

The controller applies an all-app category shield with the selected application tokens as exceptions. DayTimeline remains available under Apple's controlling-app exemption. All shield mutations go through this controller so timer UI, root lifecycle handling, and Live Activity actions cannot drift into separate implementations.

The controller is idempotent: applying the same state twice or clearing an already-empty store has no visible side effects.

### Pure decision policy

A platform-neutral policy converts the inputs below into one of two outputs: `shield` or `clear`.

Inputs:

- Timer kind: Focus or Regular.
- Timer state: running, paused, completed, or absent.
- Blocking enabled state.
- Pause behavior.
- Authorization availability.

Rules:

- Clear for Regular timers, completed timers, absent timers, disabled settings, or unavailable authorization.
- Shield for running Focus timers.
- For paused Focus timers, follow the pause preference.

Keeping this decision pure allows the full state matrix to be tested without requiring Screen Time APIs or a physical device.

### Timer lifecycle integration

Shield reconciliation occurs after the timer model has been persisted at every Focus state transition:

1. Start.
2. Pause.
3. Resume.
4. Finish or cancel.
5. Natural countdown completion while foregrounded.
6. DayTimeline scene activation.
7. Relevant setting or authorization changes.

Live Activity pause and finish commands must invoke the same reconciliation path after saving the timer. This prevents a lock-screen action from leaving the app and shield states inconsistent.

### Notification lifecycle

For a running Focus countdown with blocking enabled, DayTimeline schedules a local notification for its calculated end time.

- Pausing cancels the pending completion notification.
- Resuming schedules a new notification from the revised end time.
- Finishing or cancelling removes the pending notification.
- Reconciliation replaces stale requests rather than creating duplicates.
- The notification is informational and opens DayTimeline; it does not clear the shield by itself.

When DayTimeline becomes active, it checks the persisted timer against the current time before deciding shield state. An overdue countdown is completed first, then the shield is cleared. This ordering prevents a stale `running` value from briefly reapplying the shield.

## Persistence and Recovery

The timer remains the source of truth. A separate permanent "shield active" flag is not required because Managed Settings already persists its applied configuration.

On every app launch and scene activation:

1. Refresh the persisted timer.
2. Complete an overdue countdown if necessary.
3. Read current authorization and blocking preferences.
4. Derive the required shield state using the pure policy.
5. Apply or clear the named Managed Settings store.
6. Reconcile the pending Focus completion notification.

This makes recovery deterministic after an app crash, force quit, device restart, or missed UI callback.

If the user opens DayTimeline after a background countdown ended, step 2 changes the timer to completed and step 5 clears the shield. Merely unlocking the phone without opening DayTimeline does not trigger this flow and therefore does not clear the shield.

## Error Handling

- If Family Controls authorization is missing or revoked, clear DayTimeline's named shield store and display a settings warning.
- Tokens invalidated by authorization revocation are not reused as proof of authorization. The user must authorize again and may need to choose allowed apps again.
- If selection decoding fails, fall back to an empty whitelist rather than crashing; show a message asking the user to reselect allowed apps before enabling the feature.
- If a shield update fails, preserve timer behavior and surface a non-blocking error in settings.
- If notification permission is denied, shielding still works. Settings explain that the user will need to open DayTimeline manually when the countdown ends.
- Resetting local app data must clear the named shield store before deleting preferences and timer records.

## Platform Behavior

- iPhone/iOS: full feature.
- iPad running the iOS target: use the same behavior where Family Controls authorization is available.
- macOS: no shielding; the Settings entry is omitted or clearly marked iPhone-only. Existing macOS timer behavior is unchanged.

## Testing

### Policy tests

Cover the full matrix for:

- Focus versus Regular timer.
- Running, paused, completed, and absent states.
- Blocking enabled and disabled.
- Both pause behaviors.
- Authorization available and unavailable.

### Persistence tests

- Round-trip the enabled state, pause behavior, and encoded selection.
- Treat corrupt selection data safely.
- Verify resetting settings produces an empty whitelist and disabled blocking.

### Notification tests

- One request is scheduled for a running Focus countdown.
- Pause and finish remove the request.
- Resume replaces it with the revised end time.
- Repeated reconciliation does not produce duplicate notifications.
- Regular timers never create Focus-blocking notifications.

### Lifecycle tests

- Starting, pausing, resuming, finishing, and cancelling Focus produce the expected policy decision.
- An overdue background countdown is completed before shield reconciliation on app activation.
- Opening DayTimeline after expiration clears the shield.
- Unlocking without opening DayTimeline is not treated as a release event.
- Authorization revocation clears the named store.
- Live Activity pause and finish use the same reconciliation behavior.

### Build and device verification

- Build the macOS app to confirm conditional compilation remains intact.
- Build the iOS app and existing extensions.
- On a physical iPhone, verify authorization, strict empty-whitelist behavior, selected allowed apps, pause/resume, notification opening, and recovery after force quitting the app.

## Acceptance Criteria

- With the setting off, all timer behavior matches the current app.
- With the setting on, a running Focus timer shields all other shieldable apps except the selected whitelist and DayTimeline.
- Regular timers never shield apps.
- Default pause temporarily unblocks apps and resume restores blocking.
- A background countdown notification does not clear the shield.
- Opening DayTimeline after the countdown expires completes the timer and clears the shield without requiring a second action.
- Finishing or cancelling early clears the shield immediately.
- No duplicate completion notifications are produced.
- Missing authorization, invalid selections, and app relaunches do not crash the app or leave an unexplained state.

