# Task 7 Report — Responsive Matrix Grid and DDL Projection

## Outcome

Task 7 is implemented. `MatrixView` now renders a real responsive Matrix grid while retaining the Task 5 cached loading/error/refresh states and Task 6 setup/edit/double-click flow. `DeadlineDetailView.swift` did not require modification.

## TDD evidence

`Tests/MatrixGridSourceTests.swift` was created before production implementation.

RED command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/MatrixGridSourceTests.swift -o /tmp/MatrixGridSourceTests && /tmp/MatrixGridSourceTests
```

RED result: exit `133` with:

```text
Fatal error: MatrixGridView.swift must exist
```

GREEN used the same command and exited `0`:

```text
Matrix grid source test passed
```

The final source test requires exactly one `ScrollView([.horizontal, .vertical])`, `LazyVStack` rows, `LazyHStack` cells, one named coordinate space, pinned top/left overlay hooks, `MatrixPresentationPolicy.collapsedCards`, `+N more`, `Add item` accessibility, and the real `MatrixGridView` integration in `MatrixView`. It rejects a nested `ScrollView(.vertical)`.

## Projection contract

`MatrixDeadlineProjection` is evaluated in `MatrixGridView.init`, outside SwiftUI body evaluation.

- Matrix Items are indexed by `(rowID, periodID)` and normally hidden completed/skipped items are filtered. A completed item whose typed descriptor ID remains in `pendingCompletionIDs` stays in its original cell/order, providing the Task 8 ten-second interaction interface.
- DDL projection asks `CalendarStore.deadlineOccurrences(in:)` only for `DateInterval(matrix.startDate, matrix.endDateExclusive)`.
- A DDL maps Life Category ID to its Matrix row and uses `MatrixPlacementPolicy.periodID(for:periods:)` for half-open due-date routing.
- Missing category/row and out-of-range Period cases become `unresolvedDeadlines` with explicit reasons. Projection never edits or persists the DDL.
- Repeating DDL descriptors use `DeadlineOccurrence.id`, not the parent Deadline UUID, so later completion targets the displayed occurrence exactly.
- Completed DDL occurrences are hidden normally and retained only when their occurrence descriptor ID is pending.

## Grid and interaction architecture

- The entire surface owns one two-axis `ScrollView`; it does not synchronize independent scroll views and does not create a page per Period.
- A fixed `156` point row header and `168` point Period column width define an explicit total grid width. Each row computes one shared height from its collapsed/expanded card count, keeping headers, cells, and divider lines aligned.
- Rows and cells are lazy. The top and left overlays consume one shared `scrollOffset`. A single named-coordinate/preference probe is retained as the SwiftUI offset interface; during the macOS smoke test, the geometry preference did not continuously publish for native scrollbar movement, so a tiny platform bridge observes that same underlying `NSScrollView`/`UIScrollView` content offset and supplies the authoritative shared value. There is still one scroll owner and one offset source, not two synchronized scroll surfaces.
- Cards are partitioned into Deadline, Catch Up, and Planned groups, then sorted/collapsed by `MatrixPresentationPolicy.collapsedCards`. The default cap is four. `+N more` expands only its row.
- The cell-corner `+` is an overlay with a 24-point target and `Add item` accessibility label. It appears on hover on macOS and remains visible on iOS.
- A DDL click opens the existing `DeadlineDetailView`; Edit dismisses that sheet and opens the existing `EditDeadlineView` on the next main-queue turn, matching the established deferred-sheet flow.
- DEBUG-only smoke data supplies 20 rows × 20 Periods × 1 card per cell (400 cards). It is selected only by `DAYTIMELINE_MATRIX_GRID_SMOKE=1` and never enters a user store.

## Verification

Final focused source checks:

```text
Matrix grid source test passed
Tasks matrix surface source test passed
Matrix setup source test passed
```

Existing Matrix policy suites (`MatrixPeriodPolicyTests`, `MatrixPlacementPolicyTests`, `MatrixRolloverPolicyTests`, and `MatrixPresentationPolicyTests`) each compiled and exited `0`. `MatrixPersistenceTests` exited `0`. The full store harness exited `0` with:

```text
MatrixStoreTests: 13 required + 8 fix + 1 generation-mode + 2 generated-identity scenarios passed
```

Final project/build verification:

```text
macOS generic Debug build: ** BUILD SUCCEEDED **
iOS Simulator generic Debug build: ** BUILD SUCCEEDED **
DayTimeline.xcodeproj/project.pbxproj: OK
```

The sandboxed compiler initially could not write `~/.cache/clang/ModuleCache`, and one parallel Xcode attempt produced a malformed SwiftData macro-plugin response. The same checks were rerun sequentially with compiler/Xcode access outside the filesystem sandbox and passed; these were environment failures, not product REDs.

## Safe performance and scroll validation

The macOS app was launched from `/tmp/DayTimelineTask7Mac` using an isolated `/tmp/DayTimelineTask7Smoke.VF5SxG` home plus `DAYTIMELINE_DISABLE_CLOUD_SYNC=1` and `DAYTIMELINE_MATRIX_GRID_SMOKE=1`. No real user CloudKit store was accessed or written.

- Initial 400-card rendering completed without a full-screen spinner, with Row 1 / Period 1 / Card 1-1 aligned.
- Vertical scrolling reached Rows 13–20; row labels, cards, and horizontal dividers remained aligned while Period headers stayed pinned.
- Horizontal position `0.75` exposed Periods 11–17 and Cards `*-11` through `*-17`; the Period headers followed the cells while Rows 13–20 stayed pinned on the left.
- The smoke test exposed and led to fixes for an implicit lazy-stack width shift and for macOS geometry-preference offset delivery.

No real Instruments/SwiftUI body-invalidation trace was run: there was no safe unattended Instruments path available in this environment. The completed structural review confirms projection is precomputed once per view construction, descriptor cell lookup is dictionary-based, rows/cells are lazy, and card collapse is cell-local. Therefore the report does not claim measured Instruments evidence or measured body-invalidation counts.

## Files

- Created `Views/MatrixGridView.swift`
- Modified `Views/MatrixView.swift`
- Created `Tests/MatrixGridSourceTests.swift`
- Modified `DayTimeline.xcodeproj/project.pbxproj`
- Created this report
- `Views/DeadlineDetailView.swift` unchanged

## Fix Round 1 — Platform-exclusive scroll offset ownership

### Root cause

The initial implementation left two writers attached to the same `scrollOffset` state on both platforms: the named-coordinate preference handler and the native scroll observer. On iOS, the native observer additionally used KVO and queued every content-offset update asynchronously. A delayed native callback could therefore overwrite a newer preference value, causing pinned-header lag or jitter. The macOS native observer also treated its first `NSScrollView` as permanent and did not provide `dismantleNSView` cleanup, so a representable reattachment could retain a stale notification token.

### TDD RED / GREEN

`Tests/MatrixGridSourceTests.swift` was extended first to require platform-exclusive offset paths, exactly one iOS preference writer, exactly one macOS native writer, no iOS `UIViewRepresentable`/`UIScrollView`/content-offset KVO path, same-scroll-view attach idempotence, old-token detach before a new owner, and cleanup through both dismantle and deinit.

RED command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/MatrixGridSourceTests.swift -o /tmp/MatrixGridSourceTests && /tmp/MatrixGridSourceTests
```

RED result: exit `133` with:

```text
Precondition failed: Matrix grid offset ownership must contain MatrixGridIOSPreferenceOffsetModifier
```

After the minimal implementation, the same command exited `0`:

```text
Matrix grid source test passed
```

### Implementation

- macOS now installs only `MatrixGridMacScrollObserver`. The SwiftUI preference modifier is a no-op on macOS, so the preference producer remains available without writing state.
- iOS now uses only `MatrixGridIOSPreferenceOffsetModifier` and the named-coordinate preference. The `UIViewRepresentable`, `UIScrollView` KVO observation, and per-change `DispatchQueue.main.async` writes were removed completely.
- macOS `attach` returns immediately for the same `NSScrollView`. For a different scroll view it calls `detach()` before retaining the new owner and registering a token.
- `detach()` removes and clears the notification token plus the weak scroll view and initial origin. Both `dismantleNSView` and `deinit` call it.
- Both pinned overlays still consume the same single `scrollOffset` value, but each platform now has exactly one authoritative producer.

Only these files changed in Fix Round 1:

- `Views/MatrixGridView.swift`
- `Tests/MatrixGridSourceTests.swift`
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-7-report.md`

The project file did not need another change.

### Fresh verification

Focused and inherited source checks all exited `0`:

```text
Matrix grid source test passed
Tasks matrix surface source test passed
Matrix setup source test passed
```

Fresh generic builds used separate Derived Data paths and both exited `0`:

```text
/tmp/DayTimelineTask7Fix1Mac: ** BUILD SUCCEEDED **
/tmp/DayTimelineTask7Fix1iOS: ** BUILD SUCCEEDED **
```

Project validation exited `0`:

```text
DayTimeline.xcodeproj/project.pbxproj: OK
```

### Safe 400-card smoke

The fresh macOS Debug app ran with `CFFIXED_USER_HOME=/tmp/DayTimelineTask7Fix1Smoke.JfcShh`, `DAYTIMELINE_DISABLE_CLOUD_SYNC=1`, and `DAYTIMELINE_MATRIX_GRID_SMOKE=1`. Any local container files stayed under that disposable temporary home; real user CloudKit data was neither opened nor written.

The 20-row × 20-Period / 400-card grid was moved to the far-right and bottom positions. Visual inspection confirmed Periods 15–20 aligned with Cards `*-15` through `*-20`, Rows 13–20 aligned with Cards `13-*` through `20-*`, and both pinned overlays remained stable without a full-screen spinner. The accessibility surface reported horizontal scroll position `1`, vertical position approximately `0.996`, `Period 20`, `Row 20`, and `Card 20-20` present.

No automated iOS UI smoke was available in this environment. The iOS-specific guarantee in this round is the source assertion that excludes native KVO/async writers plus the successful fresh generic iOS Simulator build; no iOS visual-runtime claim is made.
