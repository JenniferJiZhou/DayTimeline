# Task 5 Report — MatrixStore injection and Tasks surface switch

## Status

Completed. Git was not used, initialized, or committed.

`DayTimelineApp` now creates one `CalendarStore` and one `MatrixStore` from the same existing `container.mainContext`, and passes both through `RootView` to `TasksView`. The Tasks tab persists its selected `DO`/`Matrix` surface under the required `dayTimeline.tasks.surfaceMode` key.

## TDD evidence

### RED

`Tests/TasksMatrixSurfaceSourceTests.swift` was created before the Matrix-surface production edits. The first compile exposed an executable-entrypoint issue, which was corrected without touching production code; that environmental/test-shape failure is not counted as RED.

The effective required command was then run before implementation:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/TasksMatrixSurfaceSourceTests.swift -o /tmp/TasksMatrixSurfaceSourceTests && /tmp/TasksMatrixSurfaceSourceTests
```

Result: exit `133`, with the expected missing-contract failure:

```text
Precondition failed: TasksView.swift must retain DO
```

### GREEN

The same source acceptance command was rerun after implementation. Result: exit `0`:

```text
Tasks matrix surface source test passed
```

The standalone test is intentionally not registered in the app target. It requires `DO`, `Matrix`, `dayTimeline.tasks.surfaceMode`, and preservation of `DueBoardView`, `PersonalTaskSectionView`, and `TinyTaskStripView` references.

## Implementation

- `DayTimelineApp.swift`
  - Adds `@StateObject private var matrixStore: MatrixStore`.
  - Creates it from the exact same `container.mainContext` as `CalendarStore`; no second container or store is constructed.
  - Passes both stores to `RootView`.
- `Views/RootView.swift`
  - Observes and passes `matrixStore` into `TasksView`.
  - Calls `matrixStore.refresh()` directly beside each existing calendar refresh boundary: appearance, active scene, successful CloudKit import, and command URL completion.
  - Adds no Matrix cell-level notification observer.
- `Views/TasksView.swift`
  - Adds `TasksSurfaceMode` and the required `@AppStorage` key.
  - Renders a compact segmented `DO`/`Matrix` picker, then uses a `switch` to instantiate exactly one full surface. There is no simultaneous full-surface `ZStack`.
  - Extracts the former Tasks body unchanged into `DoTasksView`, retaining the Due board, personal-task sections, memo strip, layout thresholds, and existing task interactions.
- `Views/MatrixView.swift`
  - Adds only Task 5 top-level states: local initial loading, no-Matrix setup bridge, and configured Matrix toolbar plus a lightweight period/row grid placeholder.
  - Keeps sync/error status UI nonblocking, so configured cached content remains the visible surface. The private file-local `MatrixSetupView` is deliberately only a bridge for compilation; Task 6 owns its replacement and the actual setup form.
  - Does not implement Task 7’s real grid interactions.
- `DayTimeline.xcodeproj/project.pbxproj`
  - Registers `MatrixView.swift` in the existing Views group and DayTimeline Sources build phase while retaining all earlier Matrix entries.

## Verification

Source acceptance test and project syntax check:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/TasksMatrixSurfaceSourceTests.swift -o /tmp/TasksMatrixSurfaceSourceTests && /tmp/TasksMatrixSurfaceSourceTests
plutil -lint DayTimeline.xcodeproj/project.pbxproj
```

The final source test used the actual filename `Tests/TasksMatrixSurfaceSourceTests.swift` and exited `0`; `plutil` reported:

```text
DayTimeline.xcodeproj/project.pbxproj: OK
```

macOS generic build:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=macOS' -derivedDataPath /tmp/DayTimelineTask5Mac build
```

Result: exit `0`, `** BUILD SUCCEEDED **`.

iOS Simulator generic build:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/DayTimelineTask5iOS build
```

Result: exit `0`, `** BUILD SUCCEEDED **`.

## Self-check and remaining manual verification

- Confirmed all four existing RootView calendar-refresh boundaries have adjacent `matrixStore.refresh()` calls.
- Confirmed the two stores share `container.mainContext` and no extra `ModelContainer`/store is introduced.
- Confirmed `DoTasksView` retains the old `DueBoardView`, `PersonalTaskSectionView`, and `TinyTaskStripView` references and original layout body. The old DO view is therefore retained in source.
- Confirmed the `MatrixSetupView` bridge is file-private and no separate `Views/MatrixSetupView.swift` was created ahead of Task 6.
- Confirmed no Task 7 cell interaction or real grid behavior was implemented.
- UI interaction state (switching both surfaces and relaunch restoration) was not manually exercised in an app/simulator session. The persisted `@AppStorage` binding and both-platform compilation are verified, but no manual UI confirmation is claimed.

---

## Fix Round 1 — Store-owned refresh state and cache preservation

### Root cause

The first Task 5 surface put `hasPerformedInitialRefresh` and `isRefreshing` inside `MatrixView`, then ran `matrixStore.refresh()` from an unconditional view `.task`. Recreating the Matrix surface after switching away from DO therefore ran a potentially writing refresh and could temporarily hide already-cached Matrix content. Separately, `MatrixStore.refresh` and snapshot reload catches used empty publication, which could overwrite the last known-good snapshots after a failed read.

### RED

`Tests/TasksMatrixSurfaceSourceTests.swift` was extended before the fix. It rejects view-owned `hasPerformedInitialRefresh`, view-owned `isRefreshing`, and `matrixStore.refresh()` in `MatrixView`; it requires Store-published `hasLoaded`, `isRefreshing`, and `lastRefreshError`, cached-Matrix-first rendering, and a configured-only toolbar condition. It also rejects the prior refresh catch shape that rolled back then reloaded into an empty publish.

Before the production change, the source executable failed as expected:

```text
Precondition failed: MatrixView.swift must not own hasPerformedInitialRefresh
```

### GREEN and implementation

- `Shared/Stores/MatrixStore.swift` now publishes read-only `hasLoaded`, `isRefreshing`, and `lastRefreshError`.
  - Construction finishes its local snapshot read with `hasLoaded == true`, including the no-Matrix and read-error cases.
  - `refresh(now:)` sets `isRefreshing` before work and clears it with a `defer`; it also marks loading complete on every exit.
  - A successful refresh clears `lastRefreshError`.
  - A fetch or reconciliation-save failure rolls back when needed, records the error, and leaves the last published Matrix snapshots untouched. `reloadSnapshots` no longer publishes empty snapshots from its catch.
  - A successful query that truly has no Matrix still deliberately publishes empty state; this is distinct from a failed query.
- `Views/MatrixView.swift` no longer owns refresh/loading state and has no `.task` or `matrixStore.refresh()` call. It displays a cached Matrix first regardless of refresh status, shows local loading only while Store has no cached Matrix and has not completed its first load, and otherwise shows the setup bridge.
- Matrix sync/error labels consume Store state without replacing cached matrix content. The disabled Edit toolbar is emitted only when `matrixStore.matrix != nil`.
- `Tests/TasksMatrixSurfaceSourceTests.swift` now locks the above navigation and source-level cache/error contract. `Views/TasksView.swift` was not changed in this round.

Final source-contract command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/TasksMatrixSurfaceSourceTests.swift -o /tmp/TasksMatrixSurfaceSourceTests && /tmp/TasksMatrixSurfaceSourceTests
```

Result: exit `0`:

```text
Tasks matrix surface source test passed
```

### Task 4 regression verification

Because this round changes `MatrixStore`, the focused executable was rerun:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Shared/Stores/MatrixStore.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTask5FixTests && /tmp/MatrixStoreTask5FixTests
```

Result: exit `0`:

```text
MatrixStoreTests: 13 required + 8 fix scenarios passed
```

The existing 21 scenarios retain Task 4’s mutation, rollover, reconciliation, deletion-isolation, and save-failure coverage. The new refresh status/cache contract is locked in the required standalone source acceptance test; the existing focused harness has no injectable fetch implementation with which to force a real `ModelContext.fetch` failure.

### Build and project verification

macOS generic build:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=macOS' -derivedDataPath /tmp/DayTimelineTask5FixMac build
```

Result: exit `0`, `** BUILD SUCCEEDED **`.

iOS Simulator generic build:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/DayTimelineTask5FixiOS build
```

Result: exit `0`, `** BUILD SUCCEEDED **`.

### Fix Round self-check

- Confirmed `MatrixView` contains no `matrixStore.refresh()` and no view-level refresh/loading flags.
- Confirmed cached `matrixStore.matrix` is tested before the loading condition, so a refresh cannot replace cached content with loading UI.
- Confirmed no `publishEmpty()` call exists in a Store fetch/reload catch; only a successfully read empty Matrix collection clears published state.
- Confirmed `lastRefreshError` is shown nonblockingly in both configured and no-Matrix states.
- Confirmed the configured-only toolbar condition, Task 4’s 21 scenarios, source acceptance test, both builds, and the project plist syntax check were rerun.
- No manual segmented switch or app-relaunch verification was attempted: launching the signed app could use its CloudKit entitlement and real user account/data. The persisted `@AppStorage` contract remains compilation- and source-verified only.
