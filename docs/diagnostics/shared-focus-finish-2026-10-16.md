# Phone completion not stopping the Mac focus timer

## Reported sequence

Both apps are open. A focus timer starts on Mac and appears on iPhone.
Completing it on iPhone does not stop the Mac timer.

## Reproduced causes

The native regression test uses two real SwiftData containers, separate local
timer stores and one temporary shared-focus store. It simulates delivery of
the phone's saved records, rather than the iCloud network. Publishing the Mac
start, creating the phone mirror and finishing on the phone use production
code. The Mac keeps its previously registered shared-focus object.

Before the correction, reconciling that stale object failed the assertion
`Phone finish must stop the Mac's registered timer after import`.
The coordinator trusted the view's cached records. Delivery handling also
depended on timer/view refreshes instead of applying focus changes at app level.

A second regression assertion exposed the menu-bar fallback: it selected
completed local timers as active. The general timer selector deliberately
retains completed timers for Save Session, but the running-timer menu must
exclude them.

## Correction

- Reconciliation reads current shared-focus snapshots through a fresh context
  and merges them into registered records using the existing revision and
  terminal-state conflict policy.
- An app-owned monitor reconciles after remote-store changes, successful
  CloudKit imports, relevant saves by another app context and foreground entry.
  Save notifications defer reconciliation until the save callback unwinds.
- Reconciliation saves only when it changes a record or timer.
- The menu-bar fallback accepts only running or paused timers. Completed
  sessions remain available to the Save Session flow.

## Verification

`bash scripts/run-shared-focus-tests.sh` passes all three groups:

1. Mac start, phone completion, stale Mac record, exact phone completion time,
   repeated delivery and removal from the menu-bar running fallback.
2. Delivered starts and completions applied without a timer view, including
   duplicate delivery without additional timers.
3. Actual SwiftData save notifications from a separate command context apply
   both start and completion to the app's local timer.

Both the signed macOS Debug build and the iOS Simulator Debug build succeed.
The standalone full runner reports 49 passed and 1 failed. The existing
`AppearanceLabRenderingTests` invocation cannot import `DayTimeline`; that
runner does not link the app module. The native sync tests link the built app
module separately.

This verifies state application after delivery. It does not verify the real
phone's network delivery or remove system scheduling delays such as Low Power
Mode. A real Mac/iPhone round trip remains a separate verification step.
