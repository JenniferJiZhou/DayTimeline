# Shared focus sync blocked by Low Power Mode

## User-visible symptom

A focus session started on Mac did not appear on iPhone even after the
iPhone app was brought to the foreground for 15 seconds.

## Evidence (Asia/Singapore, 2026-10-16)

- The new shared focus row was saved in the Mac's active App Group store.
  Before recovery, 49 shared focus rows existed and 48 had matching
  CloudKit mirroring metadata. The new session had no mirroring metadata.
- The existing Mac process logged no successful import/export during the
  captured interval after the test. Repeated subsequent requests reported
  Cocoa error 134417 because a request of the same type was already pending.
  That error alone does not identify the underlying cause.
- A normal app restart completed CloudKit setup and account checks. Its
  `CKFetchDatabaseChangesOperation` then remained in progress without
  completing; restarting the app alone did not restore uploading.
- At 14:19:35, the system scheduler evaluated that exact network task and
  logged `Low Power Mode Policy`, `lowPowerModeEnforced == 1`, and
  `Decision: MNP`. macOS Battery settings showed Low Power Mode = Always.
- After Low Power Mode was disabled, the same scheduler task was allowed
  to run at 14:26:03 (`DecisionToRun:1`) and completed at 14:26:07.
  DayTimeline logged `Finished export` at 14:26:06. All 49 shared focus
  rows then had mirroring metadata, with no pending-upload flag among them.

The evidence establishes a Mac-side system scheduling block and its
release. It does not independently verify that the iPhone imported this
session; its foreground test was reported by the user, and its device was
unavailable to local device tools. The original test session was already
completed by recovery time, so it should not start a running timer on iPhone.

The user authorized temporarily using Never for verification, then
restoring the original Always setting. Restoring Always allows the system
to defer future automatic iCloud requests again.
After verification, Battery settings was read back as Always and `pmset`
reported `lowpowermode 1`; the original setting was restored.

## Code correction

`SyncStatusMonitor` now reads Low Power Mode at initialization and on power
state notifications. `SyncStatusPresentation` shows a warning that updates
may be postponed, even if an earlier sync succeeded. Actual account errors
and sync failures retain priority; disabled-cloud builds still show Sync off.
This is a status correction, not a new transport or a bypass of macOS
power policy.

Regression coverage checks the warning after an earlier success, preservation
of the last-sync time, clearing the warning when Low Power Mode ends, and
account/error/disabled-sync precedence. It failed on the old presentation
behavior and passed after the fix. The changed model and monitor type-check
for macOS and iOS Simulator.
The full standalone runner completed with 49 passed and 1 failed:
`AppearanceLabRenderingTests` cannot import the app module (`no such module
'DayTimeline'`). Its existing runner invocation does not link the app module;
the failure is unrelated to the sync-status change.

## Transport limit

SwiftData/NSPersistentCloudKitContainer schedules automatic synchronization;
this app does not control the quality of service of its mirroring requests.
The existing shared-focus design's next transport checkpoint applies here:
reliable prompt timer control in Low Power Mode needs a separately designed
transport rather than a cosmetic refresh or repeated context saves. A user
initiated CloudKit path or LAN path can be evaluated for foreground use;
automatic lock-screen Live Activity startup is a separate ActivityKit push
design.

References: [Apple TN3163](https://developer.apple.com/documentation/technotes/tn3163-understanding-the-synchronization-of-nspersistentcloudkitcontainer),
[ActivityKit push notifications](https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications).
