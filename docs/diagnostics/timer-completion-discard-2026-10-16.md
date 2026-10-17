# Save Session / Discard simulator investigation

User symptom: on iPhone, opening the app sometimes restores a Save Session
sheet; tapping Discard leaves the sheet visible and apparently unresponsive.

## Measured results

Debug build, iPhone 17 Pro simulator, iOS 26.5. Synthetic local data only,
with CloudKit disabled. Each row is one tap, not a statistical benchmark.
The last column includes SwiftUI sheet dismissal and its animation.

| Scenario | Delete call | Context save | Tap to sheet disappearance |
| --- | ---: | ---: | ---: |
| Finish focus timer, discard immediately | 0.16 ms | 2.41 ms | 634 ms |
| Terminate app with completed focus timer, relaunch, discard | 6.24 ms | 18.80 ms | 654 ms |
| 10,000 historical sessions + 1,000 tasks, completed focus timer | 5.44 ms | 25.39 ms | 753 ms |
| Relaunch with that history, completed focus timer | 10.55 ms | 50.82 ms | 1,036 ms |
| Regular timer finished from calendar compact bar, with that history | 0.21 ms | 4.12 ms | 664 ms |

All five sheets disappeared and returned to the underlying app. All five
contexts reported no pending changes before the delete. The reported long
unresponsive state was not reproduced. A synchronous context save precedes
dismissal, but these measurements do not establish it as the user's cause.

Not covered: real iPhone storage/CPU, real user data, active CloudKit imports,
or contention with other pending writes. No performance fix is claimed.

## Repeating the history scenario

Build the Debug DayTimeline scheme for an iPhone simulator. In its launch
environment set `DAYTIMELINE_TIMER_COMPLETION_STRESS=1`. This fixture is
compiled only for DEBUG simulator builds, disables CloudKit for that launch,
and inserts the history once under the Simulator Stress category. When no
timer exists, it creates a completed focus timer; restarting after Discard
creates another test timer without duplicating history.

Tap Discard. Filter the simulator log for category
`TimerCompletionPerformance`. Messages mark appearance, button entry,
delete return, save return, and sheet disappearance. Session content is not
written by these timing messages.

For cold restoration of the same timer, terminate and relaunch while the
Save Session sheet remains open, then tap Discard. To test ordinary UI flows
without recreating a fixture timer at launch, unset the stress flag and keep
`DAYTIMELINE_DISABLE_CLOUD_SYNC=1` for this synthetic simulator store.

Both simulator builds completed successfully. This investigation changed
diagnostic logging and an opt-in simulator fixture; it did not change the
production discard flow. The full standalone test suite was not rerun.
