# Accumulated capture history and restored Save Session cards

## Report and scope

The user reports that an automatically restored Save Session card can still
ignore taps after the app has not been opened for a long time. The previous
Live Activity visibility correction addressed a captured crash, not every
intermittent stall. The user suspects accumulated new records.

The paired iPhone is unavailable for debugging today; the user cannot connect
it now. No new build has been installed on the phone and its current freeze
has not been sampled. The tests below isolate one source of startup work, not
the complete real-device cause. CloudKit delivery is not simulated.

## Observed extra work

`CalendarStore.init` and the foreground App Capture presentation cycle both
call `purgeExpiredReviewSessions`. The unlock observer calls
`shouldEndLiveActivitiesAfterDeviceUnlock`. Previously both operations fetched
every pending-capture row, including confirmed history, then filtered in Swift
on the main actor. Their costs can grow when historical captures accumulate,
even when there is no cleanup or open session to process.

A disposable on-disk SwiftData probe measured the existing implementation with
10,000 confirmed captures and matching synthetic raw events:

| Check | Before | After |
| --- | ---: | ---: |
| Expired review cleanup, no matching reviews | 328.07 ms | 3.43 ms |
| Unlock open-session check, no open sessions | 324.97 ms | 1.28 ms |

With 1,000 genuinely expired reviews, deletion still took about 233–239 ms.
This correction reduces unrelated-history reads; it does not eliminate the
cost of necessary deletion, other history scans or external system services.
All timings are host measurements, not an iPhone latency guarantee.

## Bounded correction

- Select expired reviews in the database, retaining the inclusive 12-hour
  boundary. Exclude the other known states so unknown legacy raw states still
  receive the model's existing `needsReview` fallback.
- Check only for an open session with no end time, using a limited count query
  instead of materializing the full history.
- Leave deletion of linked events, retention duration, presentation scheduling,
  sync and saved records unchanged.

`Tests/AppCaptureBacklogTests.swift` compares each no-work check against a
full scan of 5,000 synthetic confirmed records on the same host, with a generous
relative budget and monotonic timing. Both cases failed on the previous code
and pass with bounded queries. Semantic cases check the retention boundary,
unknown states, linked-event deletion, ready/open preservation, unsaved open
insertion and pending deletion. A separate read-only review also probed eight
unsaved insert/update/delete cases; no blocking semantic difference was found.

## Simulator route

The existing isolated iPhone 17 Pro simulator (iOS 26.5) ran the current app.
The existing `DAYTIMELINE_TIMER_COMPLETION_STRESS=1` flag disables CloudKit and
seeds 10,000 synthetic Actual sessions, 1,000 tasks and a completed focus timer.
The additional simulator-only `DAYTIMELINE_CAPTURE_BACKLOG_STRESS=1` flag adds
9,000 confirmed captures and 1,000 ready captures, once for its fixture ID.
These records stay inside the isolated simulator.

The restored Save Session card's Discard worked. The measured callback took
26.53 ms, including a 25.76 ms save, and the sheet disappeared 1.044 seconds
after the tap. The next App Confirm sheet showed exactly 1,000 pending sessions.
Not Now also closed it back to the calendar. This is accumulated-data testing;
it does not reproduce hours of real device suspension or CloudKit importing.

## Verification

- Full standalone suite: **73 passed, 0 failed**.
- Focused backlog checks: passed; added unsaved-context cases ran separately
  after the full suite had compiled this test file.
- Current iOS simulator build: succeeded.
- Scoped independent review: no critical or important findings.
- Signed iPhone build: succeeded; not installed because the phone is unavailable.

Evidence logs are under `/tmp/daytimeline-backlog-*`; the throwaway performance
probe uses only its own temporary stores. No user database was copied or edited,
and no Mac power preference was changed in this investigation.

After testing, the fixture app was uninstalled from the isolated simulator.
Its synthetic app-group directory was verified absent and the simulator was
shut down, preventing a later ordinary launch from syncing fixture history.
