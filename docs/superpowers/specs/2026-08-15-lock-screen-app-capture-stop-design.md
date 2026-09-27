# Lock-Screen App Capture Stop Design

## Goal

When the phone locks, truly finish and persist the current App Capture session and remove its Live Activity from the Lock Screen as reliably and promptly as public iOS APIs allow.

## Current Failure

`AppCaptureDeviceLockMonitor` receives the protected-data lock notification, closes open sessions synchronously, and then starts an unprotected asynchronous task to end all App Capture Live Activities. iOS can suspend the process during that transition, so the database session may already be closed while the Lock Screen card continues displaying its timer.

The widget extension cannot detect that its Lock Screen view has been rendered and report that appearance back to the app. The implementation must therefore strengthen the existing lock-notification path instead of attempting screenshot, layout, or page-format recognition.

## Design

### Primary lock path

1. Receive `UIApplication.protectedDataWillBecomeUnavailableNotification`.
2. Close every open App Capture session synchronously using the notification handling time as the recorded end time.
3. If at least one session was closed, request a finite iOS background task before starting asynchronous ActivityKit cleanup.
4. End every App Capture Live Activity with `.immediate` dismissal.
5. End the iOS background task when cleanup completes. Its expiration handler must also end the background-task assertion without starting additional work.

The background assertion exists only long enough to finish ActivityKit cleanup. It must not keep the app running or extend the captured duration.

### Recovery path

When protected data becomes available again or the app next becomes active, inspect persisted App Capture sessions. If no open session remains, request `endAll()` again. This makes cleanup idempotent and removes a card left behind if iOS expired or interrupted the primary cleanup.

Do not end Live Activities during recovery when any App Capture session is still open. This prevents an unrelated activation or transient lifecycle event from hiding a valid timer.

## Structure

- Keep persistence decisions in `AppCaptureReconciler`.
- Add a small, independently testable decision helper that answers whether recovery cleanup is allowed from the current pending-session states.
- Keep UIKit background-task ownership and ActivityKit calls inside `AppCaptureDeviceLockMonitor`.
- Make background-task completion single-shot so normal completion and expiration cannot both end the same task.

No SwiftData schema changes, private APIs, image recognition, or fixed time subtraction are included.

## Error Handling

- A persistence failure leaves Live Activities untouched and reports the existing debug assertion; this avoids presenting a stopped card while the underlying session remains open.
- ActivityKit cleanup stays safe to repeat because ending an already-ended activity is harmless.
- Background-task expiration releases the assertion immediately. Recovery performs the next safe cleanup attempt.

## Validation

- Add a failing regression test/self-test for the recovery decision: cleanup is allowed only when there are no open sessions.
- Verify the test fails before adding the decision helper, then passes after the minimal implementation.
- Run the existing App Capture/store-split self-tests.
- Build the complete iOS target with signing disabled.
- On a physical iPhone, start an App Capture session, lock the phone repeatedly, and verify the session closes and the Lock Screen card disappears without pressing Finish. Also verify that unlocking with a genuinely open session does not remove its card.

## Platform Limitation

Apple does not provide a public callback for “this Live Activity Lock Screen view just appeared.” The protected-data notification can itself arrive slightly after the display turns off. This design fixes the observed orphaned/running card after lock confirmation and adds recovery, but cannot promise frame-exact detection of the screen-off moment.
