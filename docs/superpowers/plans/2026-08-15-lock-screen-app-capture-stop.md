# Lock-Screen App Capture Stop Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Reliably finish a locked phone's App Capture session and remove its Lock Screen Live Activity, with a safe cleanup retry after unlock.

**Architecture:** Keep session closure in `AppCaptureReconciler`, and strengthen `AppCaptureDeviceLockMonitor` with a finite UIKit background-task assertion around the asynchronous ActivityKit dismissal. Add an idempotent recovery decision based on persisted open sessions and a single-shot cleanup generation so completion and expiration cannot release the same background task twice.

**Tech Stack:** Swift 5, SwiftUI, SwiftData, UIKit, ActivityKit, existing debug store-split/App Capture self-test.

## Global Constraints

- Do not change the SwiftData or CloudKit schema.
- Use only public iOS APIs; do not inspect screenshots or the rendered Lock Screen view.
- Do not subtract a fixed number of seconds from captured time.
- Close and save the App Capture session before dismissing its Live Activity.
- Never dismiss Live Activities during recovery while any App Capture session remains open.
- The project is not a Git repository, so commit steps are omitted.

---

### Task 1: Add tested cleanup decisions

**Files:**
- Modify: `DayTimelineApp.swift:990-1025`
- Modify: `Shared/Stores/AppCaptureReconciler.swift:140-183`
- Modify: `Shared/Utils/AppCaptureIntents.swift:202-246`

**Interfaces:**
- Produces: `AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(in:) throws -> Bool`.
- Produces: `AppCaptureLiveActivityCleanupGate.begin() -> UUID` and `finish(_:) -> Bool` under `#if os(iOS)`.
- Consumes: persisted `PersistedPendingAppSession.state` and open-session invariant `state == .open && endAt == nil`.

- [x] **Step 1: Add failing self-test assertions**

Extend `runAppCaptureSelfTest()` after the device-lock assertion. Create one open session and assert that `shouldEndLiveActivitiesAfterDeviceUnlock(in:)` is `false`; close it and assert the result becomes `true`.

Under the iOS compilation condition, add a small debug assertion block that begins a cleanup generation, verifies a wrong generation cannot finish it, verifies the matching generation finishes once, and verifies a second finish returns `false`.

- [x] **Step 2: Verify RED**

Run the macOS build with the store-split self-test sources and the iOS build.

Expected: compilation fails because `shouldEndLiveActivitiesAfterDeviceUnlock`, `AppCaptureLiveActivityCleanupGate.begin`, and `finish` do not exist.

- [x] **Step 3: Implement the minimal decisions**

In `AppCaptureReconciler`, fetch pending sessions and return `false` when any session satisfies `state == .open && endAt == nil`; otherwise return `true`.

Add this iOS-only value type near the monitor:

```swift
struct AppCaptureLiveActivityCleanupGate {
    private var activeGeneration: UUID?

    mutating func begin() -> UUID {
        let generation = UUID()
        activeGeneration = generation
        return generation
    }

    mutating func finish(_ generation: UUID) -> Bool {
        guard activeGeneration == generation else { return false }
        activeGeneration = nil
        return true
    }
}
```

- [x] **Step 4: Verify GREEN**

Build macOS, launch with `DAYTIMELINE_RUN_STORE_SPLIT_SELF_TEST=1`, and confirm output contains `DayTimeline store split and app capture self-tests passed`. Build the complete unsigned iOS target and expect exit status 0.

---

### Task 2: Protect ActivityKit dismissal and add unlock recovery

**Files:**
- Modify: `Shared/Utils/AppCaptureIntents.swift:202-246`

**Interfaces:**
- Consumes: `AppCaptureLiveActivityCleanupGate`, `AppCaptureReconciler.shouldEndLiveActivitiesAfterDeviceUnlock(in:)`, `UIApplication.beginBackgroundTask(withName:expirationHandler:)`, and `AppCaptureLiveActivityManager.endAll()`.
- Produces: lock-confirmed cleanup that owns and releases one finite background-task identifier, plus idempotent recovery when protected data becomes available or the app becomes active.

- [x] **Step 1: Register the recovery notification**

In `install(modelContainer:)`, observe both protected-data notifications and `UIApplication.didBecomeActiveNotification`. Keep the existing unavailable selector for the primary lock path and use the recovery selector when protected data becomes available or the app becomes active.

- [x] **Step 2: Start protected Live Activity cleanup after persistence succeeds**

After `closeOpenSessionsForDeviceLock` returns a positive count, call a private `endLiveActivitiesWithBackgroundTime()` method. That method must:

1. Finish any previous owned background task.
2. Start a new cleanup generation.
3. Request a UIKit background task named `Finish App Capture Live Activities`.
4. Launch a main-actor task that awaits `AppCaptureLiveActivityManager.endAll()` and then releases the matching background task.
5. Use the expiration handler to release that same generation without starting more cleanup.

- [x] **Step 3: Add safe recovery**

When protected data becomes available, call `shouldEndLiveActivitiesAfterDeviceUnlock(in:)`. If it returns `true`, run the same protected cleanup method; if it returns `false`, leave all Live Activities intact. Preserve the existing debug assertion behavior for persistence errors.

- [x] **Step 4: Build and run all automated verification**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug -destination 'generic/platform=macOS' -derivedDataPath /tmp/DayTimelineLockStopMac CODE_SIGNING_ALLOWED=NO build
CFFIXED_USER_HOME=/tmp/DayTimelineLockStopSelfTest DAYTIMELINE_RUN_STORE_SPLIT_SELF_TEST=1 /tmp/DayTimelineLockStopMac/Build/Products/Debug/DayTimeline.app/Contents/MacOS/DayTimeline
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath /tmp/DayTimelineLockStopIOS CODE_SIGNING_ALLOWED=NO build
```

Expected: both builds exit 0; the app self-test prints its passed marker before the sandboxed GUI process exits.

- [ ] **Step 5: Physical-device acceptance**

Start a tracked App Capture session, lock the iPhone repeatedly, and confirm the session is persisted as finished and the Lock Screen card disappears without tapping Finish. Unlock and confirm no orphan card returns. Start a genuinely open session and confirm a normal foreground activation does not dismiss it.
