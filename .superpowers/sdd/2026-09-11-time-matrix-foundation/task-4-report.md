# Task 4 Report — MatrixStore and transactional configuration editing

## Status

Completed. Commits: N/A (Git was not used or initialized).

Implemented the `@MainActor final class MatrixStore: ObservableObject`, its typed error surface, immutable published snapshots, rollover/reconciliation behavior, transactional configuration preview/apply, all requested item and Matrix mutations, the focused in-memory SwiftData executable, and the Xcode project registration. No UI work was started.

## Implementation

- `MatrixStore` retains only the caller-provided `ModelContext`. It does not construct or retain a `ModelContainer`, `ModelConfiguration`, store URL, or schema.
- Published state is value-only and externally immutable:
  - `matrix: MatrixConfigurationDraft?`
  - sorted `[MatrixPeriodSnapshot]`, `[MatrixRowSnapshot]`, and `[MatrixItemSnapshot]`
  - `itemsByCell`, whose leaf arrays contain the same sorted item snapshots
- The initializer accepts an existing `ModelContext` and an optional active Matrix ID. Mutations that target another Matrix publish that Matrix after a successful save; a deleted active Matrix falls back deterministically to the oldest remaining Matrix.
- All requested entry points are present with the brief's signatures:
  - `refresh(now:)`
  - `createMatrix(from:now:)`
  - `previewConfigurationChange(_:)`
  - `applyConfigurationChange(_:now:)`
  - `createItem(title:note:rowID:periodID:now:)`
  - `updateItem(id:title:note:now:)`
  - `migrateItem(id:to:now:)`
  - `skipItem(id:now:)`
  - `setItemCompleted(id:isCompleted:now:)`
  - `placeItem(id:rowID:periodID:now:)`
  - `deleteItem(id:)`
  - `deleteMatrix(id:)`
- `MatrixStoreError` has exactly the requested cases and converts configuration-policy errors to `.invalidConfiguration`.
- Configuration validation completes before structural mutation. It validates nonempty names/titles, Matrix/row identity consistency, unique row IDs and category bindings, unique period IDs, valid nonoverlapping half-open ranges, and containment within the Matrix range.
- Generated weekly/fixed-day Matrix boundaries use the same calendar-day normalization as `MatrixPeriodPolicy`. This prevents a generated configuration from becoming invalid when read back as an explicit custom snapshot.
- Each real mutation performs one `modelContext.save()`. Save failure calls `rollback()`, refreshes from persisted state, and throws `.saveFailed`. No partially edited snapshots are published.
- No-op state/placement requests do not manufacture transitions. Every actual state or placement change appends one transition in the same save as the materialized item update.
- `refresh` fetches the active configuration, reconciles imported transition history, computes rollover commands with all existing nonempty idempotency keys, applies the batch, saves once only when reconciliation/commands changed persistence, and publishes fresh indexes.
- Reconciliation compares `updatedAt` with the latest `occurredAt`. A newer transition repairs stale status/current-period materialization. Latest `completed` and `skipped` transitions stay terminal even if a stale item has a later `updatedAt`; only a later latest `reopened` transition restores `.planned`.
- Manual migration resets `.catchUp`/`.needsPlacement` to `.planned`, preserves terminal completed/skipped states, updates the explicit placement range, and writes one `.manualMigration` transition.
- Configuration preview is purely computed from validated snapshots and `MatrixPlacementPolicy`; it inserts, deletes, mutates, or saves nothing.
- Configuration apply validates and precomputes every item remap before editing, then updates/inserts/deletes periods and rows, remaps items, writes structural transitions, and saves once. Remapping builds the previous range from explicit `placementStartDate` and `placementEndDateExclusive`; neither `DateInterval.contains` nor `DateInterval.intersects` decides membership.
- Deleting a row occurs through configuration apply because the specified public API has no standalone row-deletion method. Items retain their category ID, lose the removed row, and become `.needsPlacement(.missingRow)` unless the same category has a replacement row.
- Matrix deletion deletes only Matrix-owned transitions, items, rows, periods, and the Matrix. Item deletion deletes only the selected item and its transitions. Neither path fetches, writes, migrates, or deletes life categories or DDL records.

## Thirteen required scenarios

`Tests/MatrixStoreTests.swift` uses a fresh in-memory `ModelContainer` for each scenario and exercises the real `ModelContext`/SwiftData models rather than mocking the store.

1. **Initial creation:** verifies one persisted Matrix, two generated weekly periods, two rows, stable ordering, and published snapshots after the single creation save.
2. **Duplicate category rows:** expects `.invalidConfiguration(.duplicateCategoryBinding)` and verifies Matrix, period, and row tables remain empty.
3. **Empty item title:** expects `.emptyTitle` and verifies neither item nor transition is inserted.
4. **Item inheritance:** verifies the item inherits the row category and both the period ID and exact half-open placement range; the `.created` transition points to that period.
5. **Manual migration:** first produces Catch Up via refresh, then verifies migration returns the item to Planned, clears completion data, changes placement, and adds exactly one `.manualMigration` transition.
6. **Rollover idempotency:** refreshes the same rollover twice and verifies exactly one `.automaticCatchUp` transition and no second transition.
7. **Completion/reopening:** verifies `.completed` sets `completedAt`, `.reopened` clears it, and transition order is created → completed → reopened.
8. **Skipping/reconciliation:** verifies Skipped remains terminal and is not rolled over; then simulates a stale imported Planned materialization with a later `updatedAt` and verifies the latest Skipped transition wins. A later imported Reopened transition is then verified to restore Planned.
9. **Item deletion:** creates two items and verifies deleting one removes only that item and its own transition.
10. **Matrix deletion:** verifies the targeted Matrix graph is removed while another Matrix, a same-container category record, and a same-container DDL record survive. It also verifies creating a second Matrix immediately publishes the new active snapshot.
11. **Row deletion:** removes the row through configuration apply and verifies its item becomes Needs Placement with `.missingRow`, while the same-container DDL record remains untouched.
12. **Configuration preview:** replaces only the first of two periods and verifies impact is exactly one moved and one unplaced item, while item values, transitions, and persisted period IDs remain byte-for-value unchanged.
13. **Configuration apply:** first verifies an invalid duplicate-category draft cannot leak its new Matrix name, periods, or item values; then applies a valid replacement and verifies the Matrix update, period replacement, one remapped item, one unplaced item, and exactly two structural transitions appear together.

The category/DDL preservation checks use two opaque test-only SwiftData models in the same container. This keeps the brief's exact standalone production source list and verifies the important boundary directly: MatrixStore must not know or care about unrelated storage types. No product category or deadline dependency was added to the Store.

## TDD evidence

### RED

`Tests/MatrixStoreTests.swift` was created before `Shared/Stores/MatrixStore.swift`.

The brief's command was attempted first:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTests
```

That sandboxed attempt exited `1` before source checking because the default Clang module cache was not writable. Moving the module cache to `/tmp` then reached the SwiftData macro runner, which also required its normal Xcode execution permission. These environmental attempts were not counted as RED.

The effective RED used the same Task 1–3 source list, still excluding `MatrixStore.swift`, plus a writable module-cache flag:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/MatrixStoreModuleCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTests
```

Result: exit `1` for the intended missing feature. The first diagnostics were:

```text
Tests/MatrixStoreTests.swift:32:20: error: cannot find type 'MatrixStore' in scope
Tests/MatrixStoreTests.swift:92:17: error: cannot find 'MatrixStoreError' in scope
Tests/MatrixStoreTests.swift:392:20: error: cannot find 'MatrixStore' in scope
```

### GREEN

Final focused command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Shared/Stores/MatrixStore.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTests && /tmp/MatrixStoreTests
```

The successful run exits `0` and reports:

```text
1 creation
2 duplicate rows
3 empty title
4 item inheritance
5 manual migration
6 rollover idempotency
7 completion
8 skipping
9 item deletion
10 matrix deletion
11 row deletion
12 preview
13 apply
MatrixStoreTests: 13 scenarios passed
```

During GREEN, the tests exposed and drove two material corrections:

- generated periods normalize to calendar-day boundaries, so Matrix persistence now stores those same validated boundaries rather than producing a read-back draft that fails its own range validation;
- deterministic deletion tests use a fixed future test calendar, so a default current-time refresh cannot introduce an unrelated rollover transition into the deletion assertion.

## Build verification

MatrixStore was registered in the existing `Stores` group and DayTimeline Sources phase. All Task 1–3 Matrix build-file and file-reference entries remain present.

macOS build command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'platform=macOS' -derivedDataPath /tmp/DayTimelineMatrixStoreBuild CODE_SIGNING_ALLOWED=NO build
```

Result: exit `0` with `** BUILD SUCCEEDED **`.

A final incremental verification used the same project/scheme with `-destination 'generic/platform=macOS'`, `-quiet`, the `/tmp/DayTimelineMatrixStoreFinalBuild` derived-data path, and `CODE_SIGNING_ALLOWED=NO`; it also exited `0` with no diagnostics.

The log contained the two existing platform notices: macOS removed unsupported `remote-notification` from `UIBackgroundModes`, and AppIntents metadata extraction was skipped because the target has no AppIntents framework dependency. Neither notice is Matrix-related.

Project syntax check:

```bash
plutil -lint DayTimeline.xcodeproj/project.pbxproj
```

Result:

```text
DayTimeline.xcodeproj/project.pbxproj: OK
```

## Changed files

- `Shared/Stores/MatrixStore.swift` — created
- `Tests/MatrixStoreTests.swift` — created
- `DayTimeline.xcodeproj/project.pbxproj` — modified only to register MatrixStore
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-4-report.md` — created as the required report

No other product, test, project, or UI file was edited for Task 4.

## Self-check and risks

- Confirmed Store source contains no `ModelContainer` or `ModelConfiguration` construction.
- Confirmed Store source contains no product category, DDL, or deadline model reference.
- Confirmed Store source contains no `DateInterval.contains` or `DateInterval.intersects` use. Its sole `DateInterval` is constructed from explicit start/end-exclusive item fields for the existing pure placement-policy interface.
- Confirmed `previewConfigurationChange` performs no model mutation, insert, delete, or save.
- Confirmed `applyConfigurationChange` precomputes validation/remaps before its mutation closure, and the closure reaches the shared one-save/rollback helper exactly once.
- Confirmed automatic rollover passes the fetched idempotency-key set into the existing pure policy, inserts only returned commands, and repeated refresh is covered by a transition-count assertion.
- Confirmed terminal import reconciliation and later reopened behavior are exercised against real persisted models.
- Confirmed published arrays are deterministically sorted value snapshots; SwiftData model references are never published.
- Confirmed Task 1–3 project entries remain in place and `project.pbxproj` parses successfully.
- The standalone executable cannot directly count internal `ModelContext.save()` invocations without replacing the real context with a test double. Instead, it verifies both observable sides of the transactional contract: invalid configuration leaves every prior value unchanged, and valid apply makes all structural changes/remaps/transitions visible together. The production path contains one explicit save followed by rollback/reload on failure.
- No known Matrix-specific concern remains within the requested Task 4 scope. UI integration and broader store-split integration remain outside this task.

---

## Fix Round 1 — reviewer follow-up and partial-work takeover

### Takeover audit

This round began from an interrupted implementation whose changes to `MatrixStore.swift` and `MatrixStoreTests.swift` were already present but whose report had not been appended. Those changes were treated as untrusted: the focused executable was compiled and run before completion work. The inherited terminal-history regression failed at `Tests/MatrixStoreTests.swift:573`, which established a remaining reconciliation gap before the final production edit.

### Reviewer findings resolved

1. **One-save public mutations and deletion isolation.** The inherited partial change had separated `reloadSnapshots()` from the mutating `refresh(now:)` path. `performMutation` now saves once and then calls only the read-only reload; its failure path rolls back and uses that same read-only reload. `deleteItem` and `deleteMatrix` therefore cannot run rollover maintenance on surviving data after their save. Scenario 14 proves an update makes one write and does not create an automatic rollover until an explicit `refresh`; scenario 15 proves both deletion paths leave an overdue survivor and its transition history untouched; scenario 18 proves a failing injected save rolls persisted and published state back without a maintenance write.

2. **Terminal history requires a later explicit reopen.** `effectiveTransition(in:)` keeps the latest completed/skipped transition authoritative unless it has a later `.reopened`. Reconciliation now treats terminal history as authoritative even when the persisted materialization has a later (stale-import) `updatedAt`: once a later `.reopened` exists, the latest post-reopen transition is applied as one timeline result. This prevents later non-reopen transitions from leaving completed/skipped, while allowing a later manual migration after a real reopen to place the now-planned item. Scenario 16 first failed on that latter imported-timeline case, then passed after this correction.

3. **Atomic imported placement reconciliation.** Reconciliation assigns `currentPeriodId`, `placementStartDate`, and `placementEndDateExclusive` together from the selected transition destination. A nil/missing destination clears all three placement values and produces `.needsPlacement(.missingPeriod)`. Configuration remapping uses the explicit stored placement range, preventing an item reconciled A → B from being remapped using A's old range. Scenario 17 verifies A → B, an unchanged configuration apply, and then B → nil.

4. **Behavioral regressions, not source inspection.** The focused executable now runs the original thirteen required scenarios plus five fix scenarios: public-mutation maintenance boundary, deletion isolation, terminal late-transition ordering, A → B/nil placement reconciliation, and injected save-failure rollback/read-only reload. These use the real in-memory `ModelContext`; the narrowly injected save action exists only to make the otherwise impractical failure branch observable.

### RED history

No earlier RED output for the interrupted partial changes was available, so none is claimed. The inherited scenario 16 was already present before this takeover and was run before the final store change. It failed with:

```text
MatrixStoreTestsFix/MatrixStoreTests.swift:573: Precondition failed
```

That assertion requires the post-reopen imported `.manualMigration` to restore planned state and move the item to the later period. The pre-fix reconciliation chose that migration but skipped it because the materialized `updatedAt` was later; this was the root cause addressed above.

### GREEN verification

Focused executable:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/MatrixStoreFixModuleCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Shared/Stores/MatrixStore.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTestsFix && /tmp/MatrixStoreTestsFix
```

Result: exit `0`.

```text
1 creation
2 duplicate rows
3 empty title
4 item inheritance
5 manual migration
6 rollover idempotency
7 completion
8 skipping
9 item deletion
10 matrix deletion
11 row deletion
12 preview
13 apply
14 mutation maintenance boundary
15 deletion maintenance boundary
16 terminal reconciliation conflicts
17 placement reconciliation
18 save count and rollback reload
MatrixStoreTests: 13 required + 5 fix scenarios passed
```

The macOS build and `plutil` verification are recorded below after their fresh post-fix run.

### Build and project verification

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'platform=macOS' -derivedDataPath /tmp/DayTimelineMatrixStoreFixBuild CODE_SIGNING_ALLOWED=NO build && plutil -lint DayTimeline.xcodeproj/project.pbxproj
```

Result: exit `0`, `** BUILD SUCCEEDED **`, and:

```text
DayTimeline.xcodeproj/project.pbxproj: OK
```

The build emitted two existing non-Matrix warnings: `remote-notification` is unsupported on macOS, and AppIntents metadata extraction was skipped because the target has no AppIntents framework dependency.

### Files changed in Fix Round 1

- `Shared/Stores/MatrixStore.swift` — completed the terminal-history reconciliation guard so reopened timelines are reconciled correctly despite stale materialized timestamps.
- `Tests/MatrixStoreTests.swift` — retained and executed the interrupted agent's five behavioral regression scenarios; no further source edit was needed because scenario 16 supplied the observed RED case.
- `DayTimeline.xcodeproj/project.pbxproj` — unchanged in this round; MatrixStore was already registered.
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-4-report.md` — appended this Fix Round 1 audit and verification record.

### Fix Round 1 self-check

- `performMutation` has one `saveAction` invocation and never calls mutating `refresh` after save or rollback.
- `reloadSnapshots` only fetches and publishes; no rollover/reconciliation/write operation is reachable from it.
- Reconciliation's terminal gate cannot be lifted by a later non-reopen transition; an explicit later reopen is required before the later timeline result can be planned.
- Placement reconciliation writes or clears the period ID and both range endpoints together.
- The focused regression command passed all 18 scenarios after the fix.

---

## Fix Round 2 — terminal state and placement reconciliation

### Root cause and deterministic rule

Round 1 correctly made completed/skipped status terminal until a later explicit `.reopened`, but it treated the selected terminal transition as a complete item snapshot. That conflated two independent concerns:

- a completed/skipped state transition must stay authoritative for `status` and `completedAt` until a later reopen;
- placement (`currentPeriodId`, `placementStartDate`, and `placementEndDateExclusive`) can still change through a legitimate manual migration, manual placement, or structural remap without changing terminal state.

`reconcile` now resolves those concerns separately from the same ordered transition history.

1. **State lane:** `effectiveTransition(in:)` continues to use the last terminal transition until a later `.reopened`; this lane alone determines `status`, `completedAt`, and terminal clearing of `needsPlacementReason`. A nil/missing period never changes terminal status to `.needsPlacement`. A later explicit reopen restores planned state, after which the latest timeline transition applies even when a stale materialized `updatedAt` is newer.
2. **Placement lane:** only `.created`, `.automaticCatchUp`, `.manualMigration`, `.structuralRemap`, and `.manuallyPlaced` are placement-changing. A transition changes materialized placement only when newer than the materialization, except after a terminal has been explicitly reopened, when the latest placement timeline repairs stale imported materialization. While a terminal barrier remains, post-terminal automatic rollover is rejected; post-terminal `.manualMigration`, `.manuallyPlaced`, and `.structuralRemap` remain legal placement edits. Nil/missing destinations atomically clear the period ID and both range endpoints, but only turn a non-terminal item into `.needsPlacement(.missingPeriod)`.

This keeps completed/skipped items terminal with or without a cell placement, permits legal A → B placement edits, and does not reintroduce the Round 1 reopened-then-migrate regression.

### RED history

The two new behavior scenarios were added before changing `MatrixStore.swift` and were run against the Round 1 implementation:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/MatrixStoreFixRound2ModuleCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Shared/Stores/MatrixStore.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTestsFixRound2 && /tmp/MatrixStoreTestsFixRound2
```

Result: exit `1` with the expected first regression failure:

```text
MatrixStoreTestsFixRound2/MatrixStoreTests.swift:702: Precondition failed
```

That assertion is the completed A → manual-migrate B → refresh case; the old reconciliation replayed the earlier terminal transition's A placement. During the first GREEN implementation, the pre-existing reopened-then-manual-migration regression surfaced at line 579, so the placement rule was amended to allow the post-reopen timeline to repair a stale materialization. The next run exposed that the earlier skipped structural-remap expectation still asserted A; it was corrected to B because Round 2 explicitly makes terminal structural remaps legal placement edits while retaining skipped status.

### GREEN verification

Focused executable command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/MatrixStoreFixRound2ModuleCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Shared/Stores/MatrixStore.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTestsFixRound2 && /tmp/MatrixStoreTestsFixRound2
```

Result: exit `0`.

```text
1 creation
2 duplicate rows
3 empty title
4 item inheritance
5 manual migration
6 rollover idempotency
7 completion
8 skipping
9 item deletion
10 matrix deletion
11 row deletion
12 preview
13 apply
14 mutation maintenance boundary
15 deletion maintenance boundary
16 terminal reconciliation conflicts
17 placement reconciliation
18 save count and rollback reload
19 terminal migration placement
20 unplaced terminal state
MatrixStoreTests: 13 required + 7 fix scenarios passed
```

Scenario 19 covers completed A → B and skipped A → B manual migrations followed by refresh; both retain terminal state and B's exact range. Scenario 20 first creates a real persisted no-placement state, then completes or skips it and refreshes; completed retains `completedAt`, skipped retains nil `completedAt`, and both retain nil period/range values.

### Build and project verification

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'platform=macOS' -derivedDataPath /tmp/DayTimelineMatrixStoreFixRound2Build CODE_SIGNING_ALLOWED=NO build && plutil -lint DayTimeline.xcodeproj/project.pbxproj
```

Result: exit `0`, `** BUILD SUCCEEDED **`, and:

```text
DayTimeline.xcodeproj/project.pbxproj: OK
```

The existing non-Matrix notices remain: macOS removes unsupported `remote-notification`, and AppIntents metadata extraction is skipped without an AppIntents framework dependency.

### Files changed in Fix Round 2

- `Shared/Stores/MatrixStore.swift` — split state and placement reconciliation; added terminal-compatible placement selection.
- `Tests/MatrixStoreTests.swift` — added the two focused terminal-placement/no-placement scenarios and aligned the existing skipped structural-remap expectation with the new legal-placement rule.
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-4-report.md` — appended this Round 2 evidence and rationale.

`DayTimeline.xcodeproj/project.pbxproj` was not changed in this round.

### Fix Round 2 self-check

- Terminal status/completion data cannot be demoted by a nil or missing placement.
- A terminal item may have nil `currentPeriodId`, `placementStartDate`, and `placementEndDateExclusive` without becoming `.needsPlacement`.
- A non-reopened terminal rejects a later automatic rollover but accepts manual migration, manual placement, and structural remap placement updates.
- An explicit later reopen restores planned status and permits the latest subsequent placement transition to repair stale materialization.
- The focused executable passed all 20 scenarios and the macOS build plus `plutil` passed.

---

## Fix Round 3 — reopened timelines do not revive terminal-interval rollover

### Rule

Round 2 intentionally lets a later `.reopened` resume the placement timeline so an imported post-reopen manual migration is not hidden by a stale materialized timestamp. The placement selector therefore needed one additional timeline boundary: an `.automaticCatchUp` that occurred after a completed/skipped transition and before the next `.reopened` is invalid forever. A later reopen must not retrospectively make it eligible.

`latestPlacementTransition` now filters that case with `isAutomaticDuringTerminalInterval(_:in:)`. For each automatic transition, it finds a preceding terminal transition and rejects the automatic event unless an explicit reopen occurred strictly between them. This preserves the Round 2 rules:

- manual migration, manual placement, and structural remap remain legal placement edits during a terminal interval and after reopen;
- automatic rollover remains eligible when it occurs after a reopen;
- terminal-interval automatic rollover never becomes eligible merely because a later reopen exists.

### RED history

Scenario 21 was added before the selector change. It creates A at t1, completes at t2, inserts imported automatic A → B at t3, inserts reopened at t4, and refreshes. Against the Round 2 implementation, the focused command exited `1`:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/MatrixStoreFixRound3ModuleCache Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Shared/Stores/MatrixStore.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTestsFixRound3 && /tmp/MatrixStoreTestsFixRound3
```

```text
MatrixStoreTestsFixRound3/MatrixStoreTests.swift:805: Precondition failed
```

That assertion expects A after reopen; the old selector reselected the t3 automatic transition because the terminal barrier was no longer active.

### GREEN verification

The same focused command exited `0` after the filter was added:

```text
1 creation
2 duplicate rows
3 empty title
4 item inheritance
5 manual migration
6 rollover idempotency
7 completion
8 skipping
9 item deletion
10 matrix deletion
11 row deletion
12 preview
13 apply
14 mutation maintenance boundary
15 deletion maintenance boundary
16 terminal reconciliation conflicts
17 placement reconciliation
18 save count and rollback reload
19 terminal migration placement
20 unplaced terminal state
21 reopened automatic timeline
MatrixStoreTests: 13 required + 8 fix scenarios passed
```

Fresh macOS build and project syntax verification:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'platform=macOS' -derivedDataPath /tmp/DayTimelineMatrixStoreFixRound3Build CODE_SIGNING_ALLOWED=NO build && plutil -lint DayTimeline.xcodeproj/project.pbxproj
```

Result: exit `0`, `** BUILD SUCCEEDED **`, and `DayTimeline.xcodeproj/project.pbxproj: OK`. The existing non-Matrix macOS `remote-notification` and AppIntents metadata notices remain.

### Files changed in Fix Round 3

- `Shared/Stores/MatrixStore.swift` — filters automatic placement transitions that fell inside a terminal interval.
- `Tests/MatrixStoreTests.swift` — adds scenario 21 for terminal-interval automatic rollover followed by reopen.
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-4-report.md` — appends this Round 3 record.

### Fix Round 3 self-check

- Scenario 21 proves reopening restores planned status without moving from A to B through the invalid t3 automatic event.
- Scenario 16 still distinguishes invalid automatic terminal effects from legal structural terminal placement edits.
- Scenarios 19 and 20 still protect manual terminal migration and terminal no-placement state.
- All 21 focused scenarios, the macOS build, and `plutil` passed.
