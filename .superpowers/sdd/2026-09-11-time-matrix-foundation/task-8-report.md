# Task 8 Report — Matrix Item interactions and Needs Placement

## Status

DONE_WITH_CONCERNS. Commits: N/A (this checkout has no Git metadata; Git was not initialized or used). The implementation and all available automated checks are complete; the concern is limited to the absence of a wall-clock SwiftUI UI automation run at the 9.9/10-second boundary.

Task 8 now provides the shared Matrix Item add/detail/edit sheet, later-Period migration, skip and destructive item-only deletion, immediate completion with an independently reversible ten-second in-cell presentation, occurrence-specific DDL completion, and combined Needs Placement repair. No files outside the six planned product/test/project files and this required report were changed for this task.

## Implementation

### Matrix Item add, detail, and edit

- `MatrixItemDetailView` is used for both creation and existing-item detail/edit.
- A cell's add button supplies its inherited row and Period. The sheet displays Row, Category, and Period as read-only values while allowing Title and optional Note edits.
- Save is disabled after whitespace/newline trimming when the title is empty. Persistence goes through `MatrixStore.createItem` or `MatrixStore.updateItem`; MatrixStore remains responsible for final trimming and validation.
- A Matrix Item card click opens that same sheet in edit mode. DDL clicks continue to open the existing deadline detail flow.

### Migration, skip, and delete

- Matrix Item cards expose `Move to Next Period`, `Choose Period…`, `Skip`, and `Delete…` only while not in the pending-completion window.
- Later Periods are sorted by `sortOrder`, with start date as a deterministic tie-breaker. Next Period selects the first later Period and disables when none exists; the chooser includes only later Periods.
- Migration calls `MatrixStore.migrateItem`. Skip calls `MatrixStore.skipItem`, so the item remains stored while its published terminal status immediately removes it from the visible projection.
- Delete opens a destructive confirmation and calls only `MatrixStore.deleteItem`. The inherited Store behavior test verifies that this removes only the selected item and its transitions.
- Hard Deadline cards receive none of the Matrix Item migration, skip, or deletion actions.

### Exact in-cell completion and reversal

- Before persistence, `MatrixView` captures the full descriptor and visible index in `PendingMatrixCompletion(token:card:originalIndex:)`, keyed by the typed card/occurrence ID.
- Matrix completion is persisted immediately with `MatrixStore.setItemCompleted(..., true, ...)`. DDL completion calls `CalendarStore.toggleDeadlineCompletion(occurrence.displayDeadline)`, preserving the displayed occurrence's due date so a repeating DDL updates only that occurrence.
- The captured card is restored to its original cell for the transient interval. Its checkbox/control styling is gray and its title is struck through.
- Each card owns a separate task and UUID cancellation token. Removal sleeps for `MatrixPresentationPolicy.completedHideDelay` and checks that the stored token still matches before removing only that card.
- Clicking the same checkbox while pending persists Matrix reopen or toggles the same displayed DDL occurrence, then cancels/removes only that card's timer state. There is no Undo banner.
- `onDisappear` cancels and clears all view-local timers without altering persisted completion. Pending state is never reconstructed from storage, so relaunch leaves already-completed content hidden.

### Needs Placement

- The Matrix toolbar badge shows the combined count of `.needsPlacement` Matrix Items plus unresolved projected DDL occurrences.
- Matrix Items offer only rows bound to the item's retained Life Category and the current Matrix's sorted Periods. Place calls `MatrixStore.placeItem`, which owns category validation and the `.manuallyPlaced` transition.
- When no compatible row or Period exists, the UI explains the missing configuration and links to Matrix Edit.
- Unresolved DDLs explain either a missing matching category row or an out-of-range Period and link to Matrix Edit. They never expose manual DDL placement.

## TDD evidence

### RED

`Tests/MatrixInteractionSourceTests.swift` was created before either new view or any Task 8 production change.

The brief's exact command was attempted first:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/MatrixInteractionSourceTests.swift -o /tmp/MatrixInteractionSourceTests && /tmp/MatrixInteractionSourceTests
```

It exited `1` before reaching the test because the sandbox denied the default Clang module-cache location. That environmental failure was not counted as RED. The effective RED used only a writable module-cache override:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/MatrixInteractionSourceModuleCache Tests/MatrixInteractionSourceTests.swift -o /tmp/MatrixInteractionSourceTests && /tmp/MatrixInteractionSourceTests
```

It exited `133` for the intended missing feature:

```text
Fatal error: Views/MatrixItemDetailView.swift must exist
```

### GREEN

After implementation, the same effective command exited `0`:

```text
Matrix interaction source test passed
```

The test requires the two new views and project registration; all seven MatrixStore mutation call sites; exact policy delay, per-card state/task dictionaries, token guard, strikethrough, and same-checkbox reopen; occurrence-specific DDL toggle; later-Period, skip, delete, and Needs Placement labels; category-compatible manual placement; DDL explanations without a DDL placement path; and absence of an Undo banner. It also reasserts exactly one `ScrollView([.horizontal, .vertical])` and rejects a nested vertical scroll owner.

## Verification

### Focused and inherited source tests

All exited `0`:

```text
Matrix interaction source test passed
Matrix grid source test passed
Tasks matrix surface source test passed
Matrix setup source test passed
```

### Behavior-bearing Matrix tests

All four pure policy executables exited `0`:

```text
MatrixPeriodPolicyTests
MatrixPlacementPolicyTests
MatrixRolloverPolicyTests
MatrixPresentationPolicyTests
```

The in-memory SwiftData suites were run with normal Xcode macro-plugin execution permission and exited `0`:

```text
MatrixPersistenceTests
MatrixStoreTests: 13 required + 8 fix + 1 generation-mode + 2 generated-identity scenarios passed
```

The inherited Store scenarios exercise real persistence for manual migration, completion/reopen, skip, item-only deletion, valid-category manual placement, and transition history. The Task 8 source contract additionally binds those operations to the intended UI actions, exact delay policy, independent token ownership, and displayed DDL occurrence.

### Fresh builds and project validation

Fresh generic builds used separate Derived Data paths and disabled signing:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=macOS' -derivedDataPath /tmp/DayTimelineTask8MacEscalated CODE_SIGNING_ALLOWED=NO build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/DayTimelineTask8iOS CODE_SIGNING_ALLOWED=NO build
```

Both exited `0` with:

```text
** BUILD SUCCEEDED **
```

The first sandboxed macOS build attempt hit the known SwiftData macro-plugin sandbox restriction (`sandbox_apply: Operation not permitted` / malformed plugin response). It was rerun with normal Xcode execution permission and succeeded; this was environmental, not a product failure.

Project syntax validation also exited `0`:

```text
DayTimeline.xcodeproj/project.pbxproj: OK
```

No app runtime was launched and no real CloudKit store was accessed.

## Scenario audit

- **Simultaneous completions:** per-ID pending-card and task dictionaries plus independent UUID token checks prevent one timer from removing or cancelling another.
- **Reversal immediately before expiry (including the 9.9-second boundary):** the same checkbox reaches the pending branch, persists the inverse state first, cancels that card's task, and removes that pending entry; a late task can no longer pass the token lookup.
- **Expiry at the policy delay:** the scheduled task uses `MatrixPresentationPolicy.completedHideDelay` directly; the policy executable verifies that constant is exactly ten seconds.
- **Close/reopen:** disappearance clears only transient tasks/dictionaries; completed persistence remains. Because no timer state is reconstructed, completed Matrix Items/DDLs remain hidden after recreation.
- **Repeating DDL:** both complete and reverse paths pass `occurrence.displayDeadline`; inherited `CalendarStore.toggleDeadlineCompletion` keys repeating completion by that displayed due date.
- **Migration, skip, deletion, placement:** UI call paths are asserted and the corresponding real MatrixStore mutations/transitions are covered by the inherited in-memory suite.

The timing/concurrency checks above are structural source assertions plus behavior-bearing policy/store tests; no wall-clock SwiftUI UI automation was run. This is the remaining verification limitation, not a known functional defect.

## Changed files

- Created `Views/MatrixItemDetailView.swift`
- Created `Views/MatrixNeedsPlacementView.swift`
- Modified `Views/MatrixGridView.swift`
- Modified `Views/MatrixView.swift`
- Created `Tests/MatrixInteractionSourceTests.swift`
- Modified `DayTimeline.xcodeproj/project.pbxproj`
- Created `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-8-report.md`

## Self-review

- Confirmed every Matrix mutation goes through the existing MatrixStore API; no duplicate persistence path was added.
- Confirmed DDL completion uses the displayed occurrence and DDL cards have no migration/skip/delete or arbitrary placement UI.
- Confirmed completed cards are retained from their captured descriptor only while their view-local token exists, with no persisted timer metadata or relaunch reconstruction.
- Confirmed skip is immediately absent from the normal projection and delete remains item-scoped behind destructive confirmation.
- Confirmed Matrix Item placement is limited to rows with the retained category ID and still relies on MatrixStore for authoritative validation/transition writing.
- Confirmed Task 7's single two-axis scroll owner remains exactly one and the macOS/iOS offset paths remain platform-exclusive.
- Confirmed both new Swift files are registered exactly once in the project file and both target builds compile them.
- No known Task 8 functional defect remains. The only concern is the documented absence of wall-clock UI automation for the 9.9/10-second boundary; exact timing and race ownership are instead enforced by the source contract and policy/store tests.
