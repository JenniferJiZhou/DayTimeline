# Task 9 Report — Refresh integration, sync conflict repair, and end-to-end verification

## Status

DONE_WITH_CONCERNS. Commits: N/A (this checkout has no Git metadata; Git was not initialized or used).

The refresh/conflict work is implemented and all required automated tests, both fresh platform builds, project-plist validation, and the isolated store-split/app-capture self-test passed. The macOS walkthrough was performed only as far as the isolated app and available accessibility automation could establish truthfully. Setup/restoration, generation-mode controls, and the 20-by-20 scroll path were exercised manually; the remaining interaction-heavy walkthrough steps retain their automated source/policy/store coverage but are not claimed as manual passes.

## Binding requirements re-check

The design specification was re-read in full after implementation. The final integration preserves these phase-one boundaries:

- Matrix ordinary items remain distinct from Hard Deadline projections; DDL continues to be sourced from the existing Deadline records.
- Refresh uses the same app `ModelContext`, publishes cached/local content first, and reports sync failure without replacing an already-published Matrix with a full-screen loading state.
- Stable IDs and transition history remain the reconciliation authority. Duplicate non-empty transition keys are reduced to one retained latest record before repair/rollover.
- Terminal completion or skip forms a barrier against an older Planned snapshot. Only a later explicit Reopened transition restores Planned.
- Compensating rollover targets the Period containing the supplied current time and writes one idempotent transition for that item/boundary/target combination.
- The Task 7/8 grid and interaction contracts remain unchanged: one two-axis scroll owner, one platform-specific offset writer, cached cell projection, DDL single source of truth, and per-card completion tokens/timers.
- No Session linking, AI/Course Plan import, multi-Matrix management UI, unscheduled drawer, or completed-item display setting was added.

`Views/RootView.swift`, `Views/MatrixView.swift`, and `Views/MatrixGridView.swift` already satisfied their Task 9 integration requirements. RootView already refreshes on appearance, command completion, active-scene entry, and completed successful Cloud imports; the views already render a cached Matrix before their initial-only loading branch and show a compact refresh error. These files were verified and deliberately left unchanged rather than churned.

## Implementation

### Imported-history deduplication and reconciliation

`MatrixStore.refresh(now:)` now reduces fetched active transitions before reconciliation. Transitions with an empty idempotency key remain independent history. For each non-empty key, deterministic transition order retains the latest record and deletes earlier duplicates in the same save unit.

The retained history drives materialized-state repair and supplies the existing-key set used by `MatrixRolloverPolicy`, so a repeated import cannot both duplicate history and trigger another rollover. Duplicate deletion, reconciliation repair, and any compensating rollover are saved together. If that save fails, the context rolls back and the previously published Matrix/Period/Row/Item snapshots remain untouched.

The existing reconciliation rules remain authoritative for terminal state: completion/skip beats an older Planned snapshot, automatic placement changes during a terminal interval cannot reopen it, and a later explicit Reopened transition can legally restore Planned.

### Refresh failure publication

The new refresh regression injects a throwing save action and subscribes to the Store's published Matrix value. It verifies that a failed refresh emits no `nil` Matrix snapshot, leaves all previously published collections byte-for-byte/equality unchanged, clears `isRefreshing`, keeps `hasLoaded`, and publishes a concise error string. `MatrixView` already places the full-screen progress branch behind `!hasLoaded`; for a cached Matrix, refresh/error status stays in the compact header.

### Lifecycle/source integration lock

`MatrixGridSourceTests` now reads RootView, DayTimelineApp, and MatrixStore in addition to the grid. It locks:

- exactly four RootView `matrixStore.refresh()` call sites;
- paired Calendar/Matrix refresh on appearance and active-scene entry;
- refresh only after a completed successful Cloud import;
- both stores constructed from `container.mainContext`;
- MatrixStore refresh/error publication and transition-key deduplication;
- the stable isolated self-test marker path;
- every inherited single-scroll/platform-exclusive offset-writer assertion.

### Stable isolated self-test marker

The first real isolated self-test printed its success line, but the expected fixed marker was absent. Inspection found the marker itself was being written beneath a random `FileManager.default.temporaryDirectory` UUID, even though the brief requires a stable path under the supplied `CFFIXED_USER_HOME` Application Support directory. The random path is appropriate for the disposable SwiftData stores, but not for the externally verifiable success marker.

The DEBUG self-test now creates/removes/writes only the marker at:

```text
/tmp/DayTimelineTimeMatrixSelfTest/Library/Application Support/DayTimeline/StoreSplitSelfTest/SELF_TEST_PASSED
```

Its scratch databases remain in random temporary directories. This change is DEBUG-only and was proven by a source-contract RED/GREEN cycle plus a fresh built-app run.

## TDD evidence

### Refresh/conflict RED

The first sandboxed SwiftData compile hit the known macro-plugin sandbox failure and was not counted as RED. The effective RED used a writable module cache and normal Xcode macro execution:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc \
  -module-cache-path /tmp/MatrixStoreTask9RedCache \
  Shared/Models/MatrixDomain.swift \
  Shared/Utils/MatrixPeriodPolicy.swift \
  Shared/Utils/MatrixPlacementPolicy.swift \
  Shared/Utils/MatrixRolloverPolicy.swift \
  Shared/Utils/MatrixPresentationPolicy.swift \
  Shared/Persistence/MatrixPersistentModels.swift \
  Shared/Stores/MatrixStore.swift \
  Tests/MatrixStoreTests.swift \
  -o /tmp/MatrixStoreTask9Red && /tmp/MatrixStoreTask9Red
```

Exit code: `133`. Intended failure:

```text
MatrixStoreTask9Red/MatrixStoreTests.swift:978: Precondition failed
```

The failure was the new assertion that the repeated imported transition key leaves exactly one history record.

### Refresh/conflict GREEN

After deduplication was implemented, the equivalent command with `/tmp/MatrixStoreTask9GreenCache` and `/tmp/MatrixStoreTask9Green` exited `0`:

```text
MatrixStoreTests: 13 required + 8 fix + 1 generation-mode + 2 generated-identity + 3 refresh scenarios passed
```

The three new real-SwiftData scenarios cover:

1. two contexts importing older Planned plus duplicate Completed history, latest-history repair, deduplication, idempotent repeat refresh, then a later explicit reopen;
2. a long inactive interval in which every eligible item moves directly to the supplied current Period once, with no additional transitions on repeat refresh;
3. injected save failure preserving the complete last-good published snapshot while exposing an error.

### Stable-marker RED/GREEN

After the first built-app self-test exposed the fixed/random marker mismatch, the source contract was added before production repair:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc \
  -module-cache-path /tmp/MatrixGridSelfTestMarkerRedCache \
  Tests/MatrixGridSourceTests.swift \
  -o /tmp/MatrixGridSelfTestMarkerRed && /tmp/MatrixGridSelfTestMarkerRed
```

Exit code: `133`:

```text
Fatal error: The isolated self-test must publish its marker at the stable Application Support path
```

After `DayTimelineApp.swift` was corrected, the same source test with the GREEN cache/output path exited `0`:

```text
Matrix grid source test passed
```

## Required automated verification

All final commands below were executed from the repository root. Every listed test exited `0`.

### Six standalone Matrix executables

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9PeriodCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Tests/MatrixPeriodPolicyTests.swift -o /tmp/MatrixPeriodPolicyTestsTask9 && /tmp/MatrixPeriodPolicyTestsTask9

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9PlacementCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Tests/MatrixPlacementPolicyTests.swift -o /tmp/MatrixPlacementPolicyTestsTask9 && /tmp/MatrixPlacementPolicyTestsTask9

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9RolloverCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Tests/MatrixRolloverPolicyTests.swift -o /tmp/MatrixRolloverPolicyTestsTask9 && /tmp/MatrixRolloverPolicyTestsTask9

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9PresentationCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPresentationPolicy.swift Tests/MatrixPresentationPolicyTests.swift -o /tmp/MatrixPresentationPolicyTestsTask9 && /tmp/MatrixPresentationPolicyTestsTask9

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9PersistenceCache Shared/Models/MatrixDomain.swift Shared/Persistence/MatrixPersistentModels.swift Tests/MatrixPersistenceTests.swift -o /tmp/MatrixPersistenceTestsTask9 && /tmp/MatrixPersistenceTestsTask9

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9StoreFinalCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Shared/Stores/MatrixStore.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTestsTask9 && /tmp/MatrixStoreTestsTask9
```

The four pure-policy executables and MatrixPersistence are intentionally silent on success. MatrixStore printed:

```text
MatrixStoreTests: 13 required + 8 fix + 1 generation-mode + 2 generated-identity + 3 refresh scenarios passed
```

### Four source-contract executables

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9SurfaceCache Tests/TasksMatrixSurfaceSourceTests.swift -o /tmp/TasksMatrixSurfaceSourceTestsTask9 && /tmp/TasksMatrixSurfaceSourceTestsTask9

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9SetupCache Tests/MatrixSetupSourceTests.swift -o /tmp/MatrixSetupSourceTestsTask9 && /tmp/MatrixSetupSourceTestsTask9

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9GridCache Tests/MatrixGridSourceTests.swift -o /tmp/MatrixGridSourceTestsTask9 && /tmp/MatrixGridSourceTestsTask9

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9InteractionSourceCache Tests/MatrixInteractionSourceTests.swift -o /tmp/MatrixInteractionSourceTestsTask9 && /tmp/MatrixInteractionSourceTestsTask9
```

Outputs:

```text
Tasks matrix surface source test passed
Matrix setup source test passed
Matrix grid source test passed
Matrix interaction source test passed
```

### Existing affected regressions

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/Task9CategoryCache Shared/Models/LifeCategory.swift Tests/LifeCategoryHierarchyPolicyTests.swift -o /tmp/LifeCategoryHierarchyPolicyTestsTask9 && /tmp/LifeCategoryHierarchyPolicyTestsTask9

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineMatrixInteractionCache xcrun swiftc Shared/Utils/TimelineLayout.swift Tests/TimelineInteractionPolicyTests.swift -o /tmp/TimelineInteractionPolicyTestsTask9 && /tmp/TimelineInteractionPolicyTestsTask9
```

Both exited `0` without output.

## Fresh builds and plist validation

The exact prior Task 9 Derived Data directories were checked as directories/non-symbolic-links and removed before these final builds. No workspace or user-data path was targeted.

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet \
  -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /tmp/DayTimelineTimeMatrixMac \
  CODE_SIGNING_ALLOWED=NO build

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet \
  -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/DayTimelineTimeMatrixIOS \
  CODE_SIGNING_ALLOWED=NO build
```

Both exited `0`. Because `-quiet` was used, success produced no stdout. Fresh artifacts exist at:

```text
/tmp/DayTimelineTimeMatrixMac/Build/Products/Debug/DayTimeline.app
/tmp/DayTimelineTimeMatrixIOS/Build/Products/Debug-iphonesimulator/DayTimeline.app
```

Final plist validation:

```bash
plutil -lint \
  /tmp/DayTimelineTimeMatrixMac/Build/Products/Debug/DayTimeline.app/Contents/Info.plist \
  /tmp/DayTimelineTimeMatrixIOS/Build/Products/Debug-iphonesimulator/DayTimeline.app/Info.plist
```

Exit code: `0`:

```text
/tmp/DayTimelineTimeMatrixMac/Build/Products/Debug/DayTimeline.app/Contents/Info.plist: OK
/tmp/DayTimelineTimeMatrixIOS/Build/Products/Debug-iphonesimulator/DayTimeline.app/Info.plist: OK
```

## Isolated store-split/app-capture self-test

The fresh macOS binary was launched with only the Task 9 temporary home and Cloud sync explicitly disabled:

```bash
env \
  CFFIXED_USER_HOME=/tmp/DayTimelineTimeMatrixSelfTest \
  DAYTIMELINE_RUN_STORE_SPLIT_SELF_TEST=1 \
  DAYTIMELINE_DISABLE_CLOUD_SYNC=1 \
  /tmp/DayTimelineTimeMatrixMac/Build/Products/Debug/DayTimeline.app/Contents/MacOS/DayTimeline
```

Observed stdout:

```text
DayTimeline store split and app capture self-tests passed
```

The exact fixed marker existed with content `passed` and timestamp `Sep 14 15:44:49 2026`:

```text
/tmp/DayTimelineTimeMatrixSelfTest/Library/Application Support/DayTimeline/StoreSplitSelfTest/SELF_TEST_PASSED
```

The self-test returns to the ordinary GUI event loop after printing/writing success, so the launched process does not naturally exit. It was interrupted only after the success line and marker were verified; consequently the containing PTY command ended `1` from Ctrl-C. The self-test itself reached its explicit success terminal, and the marker/content checks each exited `0`.

No real CloudKit or normal user store was opened. The scratch stores were random subdirectories of the isolated process temporary directory. A final read-only process query found no remaining `/tmp/DayTimelineTimeMatrix...` app process.

## macOS acceptance walkthrough

Two new isolated homes were used, always with `DAYTIMELINE_DISABLE_CLOUD_SYNC=1`:

- `/tmp/DayTimelineTimeMatrixAcceptance` for normal first-run/configuration/restoration.
- `/tmp/DayTimelineTimeMatrixSmoke` with existing DEBUG `DAYTIMELINE_MATRIX_GRID_SMOKE=1` for the 20-by-20 grid.

Launch commands:

```bash
env CFFIXED_USER_HOME=/tmp/DayTimelineTimeMatrixAcceptance \
  DAYTIMELINE_DISABLE_CLOUD_SYNC=1 \
  /tmp/DayTimelineTimeMatrixMac/Build/Products/Debug/DayTimeline.app/Contents/MacOS/DayTimeline

env CFFIXED_USER_HOME=/tmp/DayTimelineTimeMatrixSmoke \
  DAYTIMELINE_DISABLE_CLOUD_SYNC=1 \
  DAYTIMELINE_MATRIX_GRID_SMOKE=1 \
  /tmp/DayTimelineTimeMatrixMac/Build/Products/Debug/DayTimeline.app/Contents/MacOS/DayTimeline
```

When name-only app discovery initially selected an older already-running DayTimeline process showing normal user content, no interaction was performed. Automation was rebound to the exact fresh-built executable path before any acceptance action. This prevented the walkthrough from touching the user's real store.

| # | Walkthrough result | Evidence / limitation |
| --- | --- | --- |
| 1 | PASS for isolated first-open state | Tasks opened with accessibility values `DO: 1`, `Matrix: 0`; the existing DO view rendered an empty fresh-store structure. This proves the Matrix switch does not replace the DO surface, but it does not compare the user's populated real store because that store was intentionally not opened. |
| 2 | PASS | Switching to Matrix showed first-run name/range/weekly preview. After adding a row and saving, the grid appeared. Relaunching the same isolated home and opening Tasks restored `Matrix: 1` and the configured grid/Edit surface. |
| 3 | PARTIAL manual / PASS automated | Weekly setup was created. Edit was switched to Every N Days and showed `Every 7 Days` with four Period previews; Custom showed four editable title/start/end ranges plus Add Period. Exact generation/bounds are covered by MatrixPeriodPolicy and persistence/store tests. |
| 4 | PASS automated; partial manual | Edit showed the existing category picker and validation surface. Duplicate-category and overlapping-Period save rejection are covered by policy/store/setup source tests. Automation did not intentionally manufacture and submit every invalid form combination. |
| 5 | PASS source contract; not manual | The inherited grid contract preserves the hover Add overlay above card content and four-card cap. Accessibility automation could not reliably synthesize the hover-only state, so no manual click is claimed. |
| 6 | PASS automated; not manual | DDL category/date projection, deduplication, original detail action, and non-copying are covered by MatrixGridSource, MatrixInteractionSource, and placement/store tests. A real isolated DDL was not created through UI in this walkthrough. |
| 7 | PASS automated; not manual wall-clock | Task 8 source/policy/store coverage locks per-card immediate persistence, same-checkbox reversal, independent ten-second tokens, and hide delay. No manual ten-second timing run is claimed. |
| 8 | PASS automated; not manual | Store tests cover manual migration restoring Planned and automatic rollover producing Catch Up/history. This walkthrough did not create and age a UI card across a Period boundary. |
| 9 | PASS automated; partial manual | Edit displayed the shared structure editor; preview invalidation, impact counts, and maximum-overlap/tie behavior are covered by setup source, placement policy, and MatrixStore tests. A destructive remap was not submitted manually. |
| 10 | PASS automated; not manual | Store and source tests cover row deletion moving Matrix Items to Needs Placement while DDL remains sourced from original Deadline records. No destructive UI row deletion was performed. |
| 11 | PASS | DEBUG 20-by-20 data rendered without a full-page spinner. Accessibility exposed one two-axis scroll area. Horizontal scroll reached value `1`; vertical scroll reached `0.9960988296488946`; visible content included `Card 20-20`, and the fixed row overlay reported `Row 20`. The single-owner/offset alignment implementation is additionally locked by MatrixGridSourceTests. |

The normal acceptance and smoke GUI processes were explicitly interrupted after evidence capture because a macOS app remains in its event loop. Their PTY exits were therefore `1` from Ctrl-C, not product-test failures.

Step 6 in the implementation plan remains unchecked because the entire 11-step walkthrough was not manually exercised. This report distinguishes manual evidence from automated coverage rather than upgrading unperformed checks to manual passes.

## Changed files

- `Shared/Stores/MatrixStore.swift` — deduplicate imported transition keys atomically before reconciliation and rollover.
- `Tests/MatrixStoreTests.swift` — add the three two-context/long-inactive/failure-publication refresh regressions.
- `Tests/MatrixGridSourceTests.swift` — add lifecycle/context/deduplication/stable-marker integration contracts while retaining Task 7 assertions.
- `DayTimelineApp.swift` — write the DEBUG self-test marker to the stable isolated Application Support path; keep scratch stores random.
- `docs/superpowers/plans/2026-09-11-time-matrix-foundation.md` — mark completed Task 9 steps only; leave the partially manual acceptance step open.
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-9-report.md` — this execution report.

Verified unchanged despite being listed in the planned integration scope:

- `Views/RootView.swift` — existing lifecycle and successful-Cloud-import refresh hooks already satisfy Task 9.
- `Views/MatrixView.swift` — existing cached-first/error rendering already prevents a post-first-load full-screen spinner.
- `Views/MatrixGridView.swift` — no UI churn; the one-scroll/platform-exclusive writer and cached projection invariants remain source-tested.

## Self-review

- Confirmed deduplication applies only to non-empty imported idempotency keys; legacy/explicit empty-key transitions are not collapsed.
- Confirmed deterministic ordering retains the latest duplicate record and reconciliation consumes exactly the retained set.
- Confirmed duplicate deletion participates in `needsSave`, so cleanup is durable even when no materialized item field changes.
- Confirmed save failure rolls back fetched-object mutations/deletions and exits before snapshot publication; the injected failure test observes no temporary `nil` Matrix.
- Confirmed completed/skipped terminal barriers and later explicit reopen behavior remain covered in the same two-context regression.
- Confirmed long-inactive rollover uses the caller-supplied `now`, moves each item to its containing Period, and is idempotent on repeat refresh.
- Confirmed RootView contains the existing four refresh triggers and Cloud refresh is gated by import, completion, and success.
- Confirmed the two stores share the existing main context; no new container/store name or Cloud configuration was introduced.
- Confirmed the stable marker is isolated under `CFFIXED_USER_HOME`, while all self-test data stays disposable and Cloud sync is disabled.
- Confirmed Task 7/8 source contracts all pass after integration, including exactly one two-axis scroll and platform-exclusive offset ownership.
- Confirmed both fresh platform builds include the final `DayTimelineApp.swift` marker repair and both final plists parse.
- Confirmed no Task 9 isolated app processes remained after the walkthrough.
- No known refresh/conflict/build/self-test defect remains. The only concern is incomplete manual coverage of acceptance steps 4–10; their existing automated coverage is recorded precisely above.
