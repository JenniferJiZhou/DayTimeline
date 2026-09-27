# Task 3 Report — Synchronized Matrix persistence

## Status

Completed. Commits: N/A (this checkout has no Git metadata; no repository was initialized).

The failed predecessor left no Task 3 partial implementation: both requested new files were absent, none of the five Matrix models appeared in the schemas, detached-store recovery, merge report, or development reset, and the Task 1/2 project entries were intact before this work began.

## Implementation

- Added `Shared/Persistence/MatrixPersistentModels.swift` with the five requested SwiftData models:
  - `PersistedMatrix`
  - `PersistedMatrixPeriod`
  - `PersistedMatrixRow`
  - `PersistedMatrixItem`
  - `PersistedMatrixTransition`
- All stored references are UUID scalar fields. There are no SwiftData relationships and no `@Attribute(.unique)` constraints.
- All non-optional stored properties have CloudKit-compatible defaults. Date storage defaults use the macro-compatible fully qualified spelling `Date.now`.
- Added complete initializers and enum/raw-value accessors for item status, item source, needs-placement reason, transition reason, and resulting status.
- Added all five types to the existing `synchronizedSchema` and `combinedSchema` only. `localSchema` and `legacySchema` remain unchanged.
- Extended detached-store recovery to:
  - fetch destination and source Matrix records;
  - deduplicate each type by stable `id`;
  - copy missing records, including scalar reference IDs and raw values;
  - save through the existing destination context; and
  - verify after save that every source ID set is a subset of the destination ID set.
- Added five Matrix counters to `SyncedStoreMergeReport.totalInserted`.
- Extended the development reset in the required dependency order: transitions, items, rows, periods, matrices, then category deletion.
- Registered `MatrixPersistentModels.swift` in the existing Persistence group and DayTimeline Sources phase while preserving all Task 1/2 Matrix entries.
- Did not create `MatrixStore`; that remains Task 4.

## TDD evidence

### RED

Created `Tests/MatrixPersistenceTests.swift` first. The executable constructs an in-memory schema containing all five models, inserts one linked graph through UUID scalar fields, saves, opens a fresh `ModelContext`, and checks every entity ID, reference ID, enum raw value, computed enum accessor, and stored payload value.

Required RED command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Tests/MatrixPersistenceTests.swift -o /tmp/MatrixPersistenceTests
```

The first sandboxed attempt exited `1` before compiling because Xcode's shared module cache was not writable. Re-running the exact command with cache access exited `1` for the intended feature gap, reporting all five missing symbols, beginning with:

```text
cannot find 'PersistedMatrix' in scope
cannot find 'PersistedMatrixPeriod' in scope
cannot find 'PersistedMatrixRow' in scope
cannot find 'PersistedMatrixItem' in scope
cannot find 'PersistedMatrixTransition' in scope
```

### GREEN

The first implementation compile exposed SwiftData macro diagnostics requiring fully qualified stored date defaults; replacing stored `.now` with `Date.now` resolved that framework constraint without changing the requested semantics.

Final focused command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Persistence/MatrixPersistentModels.swift Tests/MatrixPersistenceTests.swift -o /tmp/MatrixPersistenceTests && /tmp/MatrixPersistenceTests
```

Result: exit `0`; no compiler, runtime, or assertion output.

Transition idempotency deduplication is intentionally not tested here because it belongs to `MatrixStore` in Task 4, per the brief.

## Build verification

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=macOS' build
```

Result: exit `0` with `** BUILD SUCCEEDED **`.

The build logged the two existing platform notices: macOS removed unsupported `remote-notification` from `UIBackgroundModes`, and AppIntents metadata extraction was skipped because the target has no AppIntents framework dependency. Neither is Matrix-related.

Per the task boundary, the full store-split self-test was not run; Task 9 owns that verification after the final fresh build.

Project syntax verification:

```bash
plutil -lint DayTimeline.xcodeproj/project.pbxproj
```

Result: `DayTimeline.xcodeproj/project.pbxproj: OK`.

## Changed files

- `Shared/Persistence/MatrixPersistentModels.swift` (created)
- `Tests/MatrixPersistenceTests.swift` (created)
- `DayTimelineApp.swift` (modified)
- `Shared/Stores/CalendarStore.swift` (modified)
- `DayTimeline.xcodeproj/project.pbxproj` (modified)
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-3-report.md` (created; required report)

## Self-check and concerns

- Confirmed the five Matrix models occur in `synchronizedSchema` and `combinedSchema`, and do not occur in `localSchema` or `legacySchema`.
- Confirmed detached-store recovery uses stable model IDs, preserves scalar reference IDs/raw values, saves before verification, and verifies all five source ID sets.
- Confirmed `SyncedStoreMergeReport.totalInserted` includes all five new counters.
- Confirmed reset ordering is exactly transitions → items → rows → periods → matrices before deadline/life categories.
- Confirmed the project still contains the Task 1/2 `MatrixDomain`, period, placement, rollover, and presentation source entries.
- Confirmed there is no `@Attribute(.unique)`, no `@Relationship`, and no Matrix SwiftData relationship property.
- Confirmed no production store, database name, `ModelConfiguration`, or `ModelContainer` was added. The only new `ModelContainer` is the explicitly required in-memory test container.
- No known Matrix-specific concern remains within Task 3. Transition idempotency remains a policy-level uniqueness requirement until Task 4 enforces it by fetched-key deduplication.

## Fix Round 1 — duplicate stable IDs within the recovery source

### Finding and fix

The original Matrix recovery loops compared every source record only against immutable ID sets fetched from the destination before iteration. If a detached source contained two records with the same stable UUID and the destination initially lacked that UUID, both records entered the loop, both were inserted and counted, and the post-save subset verification could not detect the duplicate because it reduces IDs to a `Set`.

Updated the five Matrix recovery paths in `DayTimelineApp.swift` to use mutable `seenMatrix...IDs` sets. After each destination insertion is scheduled, its stable UUID is immediately inserted into the corresponding seen set before incrementing the merge-report counter. Later source records with that UUID are therefore neither inserted nor counted.

No model, schema, raw-value copying, save, verification, store, container, or reset behavior changed in this fix round.

### Covering test

Extended `Tests/MatrixPersistenceTests.swift` with a focused recovery source-contract regression check for matrices, periods, rows, items, and transitions. It requires each recovery block to:

1. initialize a mutable seen-ID set from the destination;
2. guard the loop using that set;
3. schedule the destination insertion;
4. register the UUID in the seen set; and
5. increment the counter only afterward.

The check also runs the required seen-set contract against a fixed two-entry duplicate UUID sample and asserts exactly one insertion/count.

Because `mergeMissingSyncedRecords` is private to the application bootstrap and cannot be linked into the small standalone persistence executable without the full app dependency graph, this is a source-contract check rather than an end-to-end detached-store merge. It locks the five concrete loop contracts and the duplicate-ID semantics, while Task 9's full store-split self-test remains the appropriate integration boundary.

### RED

Command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Persistence/MatrixPersistentModels.swift Tests/MatrixPersistenceTests.swift -o /tmp/MatrixPersistenceTests && /tmp/MatrixPersistenceTests
```

Before the production fix, the executable exited `133` with the expected contract failure:

```text
Fatal error: Missing matrix recovery marker: var seenMatrixIDs = Set(
```

### GREEN

Re-running the same focused command after updating all five loops exited `0` with no compiler, runtime, or assertion output.

### macOS build

Command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=macOS' build
```

Result: exit `0` with `** BUILD SUCCEEDED **`. The only logged warning was the existing AppIntents metadata-extraction notice; it is unrelated to Matrix recovery.

### Fix-round changed files

- `DayTimelineApp.swift`
- `Tests/MatrixPersistenceTests.swift`
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-3-report.md`

Commits: N/A.
