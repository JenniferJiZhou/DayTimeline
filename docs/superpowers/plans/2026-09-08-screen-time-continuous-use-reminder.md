# Screen Time Continuous-Use Reminder Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add an iPhone Screen Time notification after selected apps accumulate approximately 30 minutes of use inside an approximately 35-minute session window.

**Architecture:** A Foundation-only policy derives and validates timings. The iPhone app stores a dedicated Family Activity selection in an App Group and arms a one-minute seed threshold. A new Device Activity monitor extension converts the seed callback into one fixed session window, sends one local notification at the remaining threshold, and rearms after the session ends.

**Tech Stack:** Swift 5, SwiftUI, FamilyControls, DeviceActivity, UserNotifications, App Groups, Xcode project targets.

**Spec:** `docs/superpowers/specs/2026-09-08-screen-time-continuous-use-reminder-design.md`

## Global Constraints

- iOS deployment target remains 17.0; macOS deployment target remains 14.0.
- No new third-party dependencies.
- Existing focus shielding selection, store, and behavior remain independent.
- Apple privacy tokens require the user to select Xiaohongshu and WeChat manually.
- The UI describes an approximate target-plus-grace window and does not claim exact per-gap detection.
- Do not initialize or commit Git in this workspace.

---

### Task 1: Pure timing and eligibility policy

**Files:**
- Create: `Shared/Models/ScreenTimeContinuousUsePolicy.swift`
- Create: `Tests/ScreenTimeContinuousUsePolicyTests.swift`

**Interfaces:**
- Produces: `ScreenTimeContinuousUseConfiguration`, `ScreenTimeContinuousUsePolicy.normalized(targetMinutes:graceMinutes:)`, and `ScreenTimeContinuousUsePolicy.decision(enabled:isAuthorized:selectedApplicationCount:)`.

- [x] **Step 1: Write the failing policy test**

The test must assert literal results for defaults `30/5`, lower and upper bounds (`15...120`, `1...15`), seed threshold `1`, remaining threshold `target - 1`, and session duration `target + grace - 1`. It must also assert that monitoring is armed only when enabled, authorized, and at least one application is selected.

- [x] **Step 2: Run the isolated Swift test and observe RED**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/ScreenTimeContinuousUsePolicy.swift Tests/ScreenTimeContinuousUsePolicyTests.swift -o /tmp/screen-time-policy-red
```

Expected: compilation fails because the policy file or its declared types do not yet exist.

- [x] **Step 3: Implement the minimal Foundation-only policy**

Use value types with no Screen Time imports so the logic compiles on Mac and in the isolated test. The normalized configuration exposes `targetMinutes`, `graceMinutes`, `seedThresholdMinutes`, `remainingThresholdMinutes`, `sessionDurationMinutes`, and `totalWindowMinutes`.

- [x] **Step 4: Run the isolated test and observe GREEN**

Run the same compiler command and then `/tmp/screen-time-policy-green`; require exit code 0.

### Task 2: Shared preferences and app-side monitoring coordinator

**Files:**
- Create: `Shared/Utils/ScreenTimeContinuousUseCoordinator.swift`
- Modify: `DayTimeline.entitlements`
- Create: `ScreenTimeMonitorExtension/ScreenTimeMonitorExtension.entitlements`

**Interfaces:**
- Consumes: the normalized policy from Task 1.
- Produces: `ScreenTimeContinuousUsePreferences`, `ScreenTimeContinuousUseCoordinator.reconcile()`, `stop()`, shared activity/event names, and App Group suite name `group.com.JenniferJi.DayTimeline`.

- [x] **Step 1: Add a failing decision test**

Extend the policy test to assert `.stop` for disabled, unauthorized, or empty selection and `.armSeed` only for the valid combination. Observe the failure before implementing the decision branch.

- [x] **Step 2: Implement shared App Group persistence**

Encode the separate `FamilyActivitySelection` with `PropertyListEncoder`; persist enabled state and normalized target/grace values in `UserDefaults(suiteName:)`. A decode failure returns an empty selection and never touches focus-blocking preferences.

- [x] **Step 3: Implement coordinator reconciliation**

On iOS, stop only the two continuous-use activity names before applying a changed configuration. For `.armSeed`, start a daily repeating schedule covering 00:00 through 23:59 with one selected-app event at a one-minute threshold and `includesPastActivity: false`. Return an optional localized failure string for the UI.

- [x] **Step 4: Add App Group entitlements**

Add the same App Group identifier to the iPhone app and monitor extension. Do not alter CloudKit or push entitlements.

### Task 3: Background Device Activity monitor extension

**Files:**
- Create: `ScreenTimeMonitorExtension/ScreenTimeMonitorExtension.swift`
- Create: `ScreenTimeMonitorExtension/Info.plist`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: shared policy/preferences/activity names from Tasks 1–2.
- Produces: embedded extension bundle `com.JenniferJi.DayTimeline.ScreenTimeMonitor` implementing `DeviceActivityMonitor`.

- [x] **Step 1: Add the extension target and shared-source membership**

Create an iOS app-extension target with product type `com.apple.product-type.app-extension`, `APPLICATION_EXTENSION_API_ONLY = YES`, iOS 17.0, Family Controls capability, App Group entitlement, an Embed App Extensions build file, target dependency, and source membership for the monitor, policy, and coordinator files.

- [x] **Step 2: Implement seed callback behavior**

When the seed event reaches one minute, read normalized preferences, stop the seed activity, and start a non-repeating session schedule beginning immediately and ending after `sessionDurationMinutes`, with a selected-app threshold of `remainingThresholdMinutes` and `includesPastActivity: false`.

- [x] **Step 3: Implement notification and rearming behavior**

At the session threshold, add one immediate local notification using a stable identifier for that session. At session end, stop the session and rearm the seed if still enabled and valid. Invalid shared state stops both activities without notifying.

### Task 4: Screen Time settings UI and lifecycle repair

**Files:**
- Modify: `Views/SettingsView.swift`
- Modify: `Views/ScreenTimeLabView.swift`
- Modify: `DayTimelineApp.swift`
- Modify: `Shared/Utils/LocalNotificationService.swift`

**Interfaces:**
- Consumes: preferences and coordinator from Task 2.
- Produces: user-facing Screen Time configuration and app-active reconciliation.

- [x] **Step 1: Rename the Settings entry and destination**

Change `Focus App Blocking` to `Screen Time` while preserving the existing focus-protection card.

- [x] **Step 2: Add the reminder card**

Add a dedicated toggle, selected-app count, `Choose Reminder Apps` button, target stepper `15...120`, grace stepper `1...15`, target-plus-grace explanation, and an inline monitoring error. Use a second `FamilyActivitySelection` and picker presentation state so it cannot overwrite the focus whitelist.

- [x] **Step 3: Add permission-safe enable/disable flows**

When enabling, request Screen Time authorization if needed, require a non-empty selection, request local-notification authorization, then reconcile. On any failure, switch back off and display the specific reason. When disabling, stop monitoring and cancel only continuous-use notifications.

- [x] **Step 4: Reconcile on app activation and reset**

Reconcile from iOS launch/activation to repair monitoring after permission changes. Extend Reset Local Data to stop the continuous-use activities, cancel their notification, and clear only their App Group keys.

### Task 5: Verification

**Files:**
- Verify all files above.

**Interfaces:**
- Produces: evidence that pure logic, both platform builds, extension embedding, and configuration boundaries are valid.

- [x] **Step 1: Run the isolated policy tests**

Require exit code 0 and no assertions.

- [x] **Step 2: Build the complete macOS scheme**

Use a clean temporary DerivedData directory and require exit code 0. This catches accidental unguarded iOS imports.

- [x] **Step 3: Build the complete generic iOS scheme**

Use a different temporary DerivedData directory and require exit code 0. Inspect the built app's PlugIns directory to confirm both the report and monitor extensions are embedded.

- [x] **Step 4: Report the physical-device boundary honestly**

State that actual threshold delivery still requires a signed physical-iPhone run with Screen Time and notification authorization. Do not claim physical delivery from compiler or Simulator evidence.
