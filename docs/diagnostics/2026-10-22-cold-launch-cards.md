# Cold-launch automatic cards can become unresponsive

## Confirmed report

The user clarified that the app is removed from the app switcher and opened
again. The unresponsive surface is an automatically presented Save Session or
pending-record card, rather than a manually selected Week/Timer/Tasks page.
Treat this as cold-launch card restoration; do not broaden the change to all tabs.

## Investigation so far

The current code was built and run on the existing isolated iPhone 17 Pro
simulator (iOS 26.5), using the opt-in completion stress fixture with CloudKit
disabled. The fixture contains 10,000 historical sessions and 1,000 tasks.
The app was terminated with a completed timer and relaunched.

The long unresponsive period has not been reproduced. One measured Discard
operation took 7.73 ms to delete, 38.68 ms to save, and 767.32 ms from tap until
the sheet disappeared, including dismissal animation.

A sample taken immediately after cold launch shows first-frame SwiftUI layout,
SwiftData reads, and calls into FamilyControls/ManagedSettings/DeviceActivity
on the main thread. A later three-second sample is almost entirely idle on the
main thread. Neither establishes the reported real-device cause.

Debug stage timings for a subsequent cold launch:

| Stage | Duration |
| --- | ---: |
| Open persistence | 144.28 ms |
| Initialize CalendarStore | 19.71 ms |
| Initialize MatrixStore | 0.55 ms |
| Root appearance work | 55.82 ms |
| Focus blocking check during appearance | 11.18 ms |
| Project review notifications during appearance | 3.87 ms |
| Root foreground work | 11.50 ms |
| Shared focus foreground reconciliation | 1.51 ms |
| Continuous-use foreground reconciliation | 29.62 ms |

These are single diagnostic samples from a simulator, not a device performance
guarantee. System service access is a checkpoint to measure on the iPhone, not
a confirmed diagnosis. CloudKit delivery and real phone storage are not simulated.

## Diagnostic additions

`StartupPerformance` records begin/end stage names and monotonic durations in
DEBUG builds. It records no titles, notes, task content, or session identifiers.
Call sites cover persistence opening, store/monitor initialization, root
appearance/foreground work, review notification projection, focus blocking,
continuous-use monitoring and App Capture unlock reconciliation. App Capture's
card appearance and Not Now callback are also timed. Existing
`TimerCompletionPerformance` logs already mark Save Session appearance,
Discard entry, delete/save return and sheet disappearance.

These diagnostic additions measure existing work. They do not change scheduling,
automatic card presentation, persistence or sync policies. The separate functional
correction below addresses the subsequently captured Live Activity failure.
`DAYTIMELINE_STARTUP_DIAGNOSTICS=1` additionally mirrors those stage timings to
standard error for a connected developer console. This is opt-in and DEBUG-only.

## Device checkpoint

The iPhone was initially unavailable. The user then connected and unlocked the
iPhone 16 Pro (iOS 26.6.2), and the signed diagnostic update installed successfully
without removing the app or its stores.

On the first physical-device launch there was no automatic card. Timings were
454.52 ms to open persistence, 233.79 ms to initialize CalendarStore, 145.12 ms
for root appearance, 90.48 ms for its first focus-blocking check and 118.02 ms
for its first continuous-use check. These values do not establish a long stall.

The user then started a disposable focus timer, finished it, left Save Session
open and removed the app from the app switcher. After relaunch, the user reported
that Discard closed the restored card normally. The restored run did not attach
startup standard streams, so no physical-device Discard duration is claimed.
For console collection, use `devicectl device process launch --terminate-existing
--console` with the diagnostic environment flag. Attaching a console to an
already running process does not reconnect its standard streams.
Time Profiler recordings of the 45-second baseline and the 60-second restored
window reported no potential-hang events above the 250 ms reporting threshold.

At this checkpoint the intermittent failure had not been captured. The user
then supplied an additional distinguishing condition: cards originating on the
Mac appear more likely to stall. Investigation continued with that route.

## Captured failure for a Mac-origin timer

A new test timer started on Mac while the phone app was closed. macOS was on
battery with Low Power Mode = Only on Battery. At 10:39:36, `dasd` rejected that
CloudKit export activity with `Low Power Mode Policy`,
`lowPowerModeEnforced == 1`, `Decision: MNP`. An import was likewise deferred
at 10:41:12. This explains delayed test delivery, not an unresponsive button.
The earlier authorization for a temporary Never test was reused; the setting
must be restored to Only on Battery after this verification.

After upload was allowed, the iPhone console captured a concrete failure:

```
DayTimeline/TimerLiveActivityManager.swift:124:
Fatal error: Unable to start timer Live Activity: visibility
App terminated due to signal 5.
```

The original request catch used `assertionFailure`, which terminates this
Debug build. The manager could be called by a synced timer state change while
the app was not active. Apple's documentation defines
[`ActivityAuthorizationError.visibility`](https://developer.apple.com/documentation/activitykit/activityauthorizationerror/visibility)
as trying to start a Live Activity from the background. Existing Live Activities
may still be [updated or ended in the background](https://developer.apple.com/documentation/activitykit/activity).
This is an observed crash route; it does not establish that every reported
card freeze has this cause.

## Bounded correction

- Guard new Live Activity creation using the current application state,
  immediately before the system request.
- Handle a system refusal without terminating the timer or app; visibility
  can change after the foreground check.
- Retry reconciliation on foreground activation. Existing activity updates and
  endings remain available in the background.
- After awaiting the end of other activities, recheck the timer and look up
  matching activities again so another task's work is respected.

The request boundary is exercised by `LiveActivityRequestGateTests`. Extracted
pre-fix handling failed both the background-creation assertion and the thrown
visibility case. The corrected implementation passes background deferral,
survival of an observed visibility refusal and foreground creation. ActivityKit
itself is replaced only at its external request boundary in this standalone
test; real delivery requires the separate device check.

The full database snapshot request was rejected because it exceeded the
single-test verification scope. No snapshot was copied; verification uses the
test timer UI, stage timings and profiler recordings instead.

## Correction verification

- The full standalone suite passes: **71 passed, 0 failed**
  (`/tmp/daytimeline-visibility-full-tests.log`).
- The native shared-focus regression passes all three groups, including the
  Mac-start / phone-finish / Mac-stop stale-context case and real SwiftData
  other-context save delivery (`/tmp/daytimeline-visibility-focus-tests.log`).
- Signed iPhone, iOS simulator and macOS builds succeed. The signed correction
  is installed on the connected iPhone without removing its stores.
- A read-only review found no blocking issue in the scoped correction and
  independently passed the three request-boundary cases.

For the final device check, the user left the corrected app in the background
and a new disposable Mac timer named `Sync background test` was started.
The same corrected iPhone process (PID 6495) was still running when checked
after starting this test.
The initial Logging recording covers 10:55:25–10:56:56 and contains only eight
system lifecycle messages, with no app-level request timing. It therefore does
not establish that the timer was imported in the background or that the guard
ran; the foreground title and Finish/Discard result are checked separately.

At the first checkpoint the final result was pending and the Mac Low Power Mode
preference was restored from temporary Never to **Only on Battery**, confirmed
in System Settings.

### Follow-up after the test timer was missing

The user reported that `Sync background test` did not appear. The Mac still
showed that timer running. Its CloudKit export operation started at 10:55:57
but remained pending until the app quit at 11:15:41 (1184 seconds). The scoped
request metrics showed zero request/response bytes and no DNS/TCP/TLS activity;
later exports were rejected because an export was already pending. This is a
delivery checkpoint failure, so it cannot count as a phone card interaction test.

The Mac was relaunched with the test timer preserved. Its Settings page still
reported Low Power Mode delaying sync and a last-sync age of 22 minutes. The
previous authorization for temporary Never was reused again. Once Never was
selected, the app Settings page changed to Up to date / Last synced 1 second ago,
and the logs recorded completed exports at 11:17:39–11:17:40. Restart and power
changes were both involved in recovery; this does not prove restart alone or
power alone resolves every delayed export.

The user then confirmed that the exact `Sync background test` timer appeared
and **Finish and Discard both worked normally**. On the Mac, the running focus
bar disappeared after that phone completion. The 90-second iPhone Logging
recording captured Discard entering at 25.995898 seconds, its full callback
returning after **1.954 ms** (persistence save **1.828 ms**), and the sheet
disappearing **0.642 seconds** after the tap. Those are measured results for
this successful run, not a latency guarantee for every launch. No request-gate
execution was captured in this window, so it does not independently verify the
background deferral branch of ActivityKit.

A separate Actual record for this
test (10:55–11:18, about 23 minutes) remained visible. Its origin has not been
established; do not infer from this alone that Discard created it. Cleanup was
prepared in the UI and confirmation was requested because the app explicitly
says deletion cannot be undone.

This verifies the delivered Mac-origin timer and phone Finish/Discard route in
this run. It does not establish that every intermittent restored-card stall has
been eliminated or that future CloudKit delivery will be immediate in Low Power
Mode.

After successful device validation, Low Power Mode was restored again to
**Only on Battery** and read back in System Settings. The app-only recording
ended normally. The user subsequently authorized deletion of the exact remaining
test Actual record. The prepared confirmation was accepted, and the Mac calendar
was read back with `Sync background test` absent from its 10:55–11:18 slot.
No immediate iPhone or CloudKit propagation of that deletion is claimed.
