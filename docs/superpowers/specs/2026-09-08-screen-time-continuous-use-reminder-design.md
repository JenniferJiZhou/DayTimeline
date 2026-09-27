# Screen Time Continuous-Use Reminder Design

## Goal

Add an iPhone-only Screen Time setting that reminds the user after selected apps—initially intended for Xiaohongshu and WeChat—have been used for approximately 30 minutes inside a 35-minute session window.

## Platform constraint and meaning of “continuous”

Apple's public Screen Time APIs expose privacy-preserving application tokens and accumulated-usage thresholds. They do not expose foreground app transitions or exact start/stop timestamps to the app. DayTimeline therefore cannot reliably prove that every individual interruption was shorter than five minutes.

The shipped rule is the approved approximation:

- A session begins after Screen Time observes the first minute of activity in any selected app.
- During the following 34 minutes, the selected apps must accumulate another 29 minutes of activity.
- Reaching that threshold means approximately 30 minutes of selected-app use occurred within approximately 35 elapsed minutes, so the session contained no more than approximately five minutes away from those apps in total.
- Switching directly between selected apps continues the same combined counter.
- If the threshold is not reached, the session expires and the system arms a fresh first-minute detector.
- After a reminder, the current session is not reminded twice. A later session may produce another reminder.

The UI must describe this as a “35-minute window” rule rather than claiming exact per-gap detection.

## User interface

The existing Settings screen keeps a single Screen Time entry. Its destination is renamed from the focus-blocking-specific title to `Screen Time` and contains both existing focus protection controls and a new `Continuous Use Reminder` card.

The new card contains:

- An `Enable Continuous Use Reminder` toggle.
- A privacy-preserving Family Activity picker dedicated to reminder apps. It does not reuse the focus whitelist selection.
- A selected-app count.
- An adjustable usage target, defaulting to 30 minutes and constrained to 15–120 minutes because Device Activity rejects shorter monitoring intervals.
- An adjustable grace window, defaulting to 5 minutes and constrained to 1–15 minutes so the derived session interval always satisfies Apple's minimum duration.
- Explanatory text that the two values form a target-plus-grace monitoring window.
- A visible error when authorization, notification permission, selection, or monitoring setup is unavailable.

Turning the feature on with no Screen Time authorization requests authorization. Turning it on with no selected apps leaves it off and opens or directs the user to the app picker. Notification permission is requested when enabling the reminder. Turning the toggle off stops only continuous-use monitoring and leaves focus blocking unchanged.

Because Apple returns opaque tokens, DayTimeline cannot automatically locate Xiaohongshu or WeChat by name. The user selects those two apps in Apple's picker.

## Architecture

### Shared policy

`ScreenTimeContinuousUsePolicy` is Foundation-only code shared by the app, tests, and monitor extension. It validates target/grace bounds and derives the session-monitor duration and remaining threshold from the configured target. Pure policy tests cover default values, clamping, and derived timing.

### Shared preferences

`ScreenTimeContinuousUsePreferences` persists enabled state, target minutes, grace minutes, and the separate `FamilyActivitySelection` in an App Group user-defaults suite. Both the main app and monitor extension receive the same App Group entitlement. Existing focus-blocking preferences remain unchanged.

### Monitoring coordinator

The main app owns `ScreenTimeContinuousUseCoordinator.reconcile()`:

- If disabled, unauthorized, or no applications are selected, it stops the two named monitoring activities.
- If enabled and valid, it stores preferences and starts a daily repeating “seed” activity with a one-minute usage event for the selected application tokens.
- It surfaces configuration errors to the settings view instead of silently showing the toggle as active.

The seed event uses `includesPastActivity: false` so enabling or rearming does not count earlier usage from the same day.

### Device Activity monitor extension

A new `DeviceActivityMonitor` app-extension target handles callbacks while DayTimeline is not open:

- When the seed one-minute threshold fires, it stops the seed activity and starts a one-shot session activity lasting `target + grace - 1` minutes, with a selected-app threshold of `target - 1` minutes.
- When the session threshold fires, it posts one local notification and records that the session was notified.
- When the session interval ends, it clears the session marker and rearms the seed detector if the feature remains enabled.
- If preferences are missing, disabled, or have no selected apps, it stops monitoring and does not notify.

Only two monitoring activity names are used, keeping the design within a small fixed resource footprint. No per-minute polling, timers, location work, or foreground refresh loop is added.

## Notifications

The reminder is a local notification with a stable identifier scoped to the current session. Suggested copy:

- Title: `Take a short break?`
- Body: `You've used your selected apps for about 30 minutes in the last 35 minutes.`

The body uses the configured target and total window values. Replacing a notification with the same session identifier prevents duplicate delivery for one threshold callback. Disabling the setting cancels pending continuous-use notifications but does not remove unrelated timer notifications.

## App lifecycle

The coordinator reconciles when:

- The continuous-use toggle changes.
- The reminder app picker closes.
- Target or grace values change.
- Screen Time authorization is refreshed.
- The iPhone app becomes active, so monitoring is repaired after settings or permissions change outside the app.

Mac displays an iPhone-only explanation and never starts Device Activity monitoring.

## Failure handling

- Authorization denied: keep the feature off and show the existing authorization guidance.
- Notification denied: keep monitoring off and explain that notifications must be enabled in iOS Settings.
- Empty app selection: keep the feature off and prompt for Xiaohongshu and WeChat selection.
- `DeviceActivityCenter.startMonitoring` failure: revert the visible toggle to off and show the localized error.
- Extension cannot decode shared preferences: stop both activities and wait for the app to repair configuration.

No monitoring failure may change, clear, or broaden the existing focus-app whitelist shields.

## Testing and verification

1. Foundation policy tests first, with observed RED then GREEN, for defaults, bounds, seed duration, session duration, and threshold derivation.
2. Coordinator behavior is kept behind small value-producing helpers so tests verify valid/invalid decisions without mocking Apple's Screen Time framework.
3. Build the full macOS and generic iOS schemes to validate conditional compilation, entitlements, extension embedding, and target membership.
4. On a physical iPhone, authorize Screen Time and notifications, select Xiaohongshu and WeChat, then validate threshold delivery. Simulator compilation is useful but Simulator Screen Time behavior is not accepted as functional proof.

## Out of scope

- Reading app names or bundle identifiers from privacy tokens.
- Exact detection of every interruption shorter than five minutes.
- Blocking apps when the reminder fires.
- Syncing Screen Time selections or monitoring state through CloudKit.
- macOS Screen Time monitoring.
