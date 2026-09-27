# Task 6 — Matrix setup and editing report

## Scope completed

- Added the reusable `MatrixSetupView(mode:draft:categories:onPreview:onSave:onCancel:)` form for both first-run Matrix creation and editing.
- Added name, inclusive UI end-date/exclusive stored-date conversion, weekly/every-N/custom period modes and previews, custom add/delete/reorder, row add/delete/reorder, Life Category binding, inline validation, Preview, Save, and Cancel.
- Edit Save previews first; a non-zero impact requires one explicit confirmation. The message reports moved and needing-placement counts and preserves DDL dates. Delete has its own confirmation with the exact Matrix Item count and states that DDL and Life Categories remain.
- Replaced the Task 5 file-private bridge. The Matrix toolbar Edit button and double-clicks on row or period titles open the shared edit sheet and focus the selected field. Cards and blank cells have no double-click action.
- Preserved the existing `MatrixStore` creation, preview, apply, deletion, cache, and reload paths. The view only calls those existing store methods.

## TDD evidence

- RED: `Tests/MatrixSetupSourceTests.swift` initially failed with `MatrixSetupView.swift must exist`.
- The existing `Tests/MatrixPeriodPolicyTests.swift` already covered generated weekly/fixed titles and the final partial period, so no duplicate assertion was added.
- GREEN: `MatrixSetupSourceTests` passed after the form and MatrixView wiring were added.
- GREEN: `MatrixPeriodPolicyTests` passed.
- GREEN: `MatrixStoreTests` passed all 21 scenarios (`13 required + 8 fix scenarios`).

## Verification

- `plutil -lint DayTimeline.xcodeproj/project.pbxproj` passed.
- Generic macOS `DayTimeline` build passed.
- Generic iOS `DayTimeline` build passed. Xcode retained its pre-existing orientation warning; it is unrelated to this task.

## Files changed

- `Views/MatrixSetupView.swift` (new)
- `Views/MatrixView.swift`
- `DayTimeline.xcodeproj/project.pbxproj`
- `Tests/MatrixSetupSourceTests.swift` was already present from the interrupted Task 6 attempt and is now green.

## Self-check and limitation

- Active non-group Life Categories are offered; archived and group-only entries are filtered. Categories bound to other rows are disabled.
- The setup form keeps stable draft IDs and normalizes row/period sort orders after reordering.
- No real CloudKit-backed app or user Matrix data was launched or manually changed. The verification is source/policy/store regression tests plus generic platform builds only.

## Fix Round 1

### Findings resolved

1. A failed refresh with no cached Matrix no longer falls through to first-run setup. It shows the stored error with `Retry`; cached Matrix content remains visible and non-blocking when present.
2. First-run Cancel is now a real navigation action in `TasksView`: it returns the Tasks surface to DO without writing. `MatrixView(calendarStore:matrixStore:)` remains usable through the callback's default value.
3. Matrix setup categories now retain parent identity and a display name. Selectable entries match the life-picker hierarchy: archived entries and group-only entries are excluded; child entries require an active group parent and display as `Parent / Child`. Rows whose previously selected category becomes unavailable fail inline validation and disable Save.
4. Rows and custom periods now expose Move Up/Move Down controls in addition to the existing move handlers, so iOS has a direct reorder path. Boundary buttons disable and both paths normalize sort order.
5. `PersistedMatrix` now stores `periodGenerationModeRawValue` and `periodFixedDayCount`, both with CloudKit-safe defaults. Its accessor round-trips weekly, fixed-N, and custom. MatrixStore create/apply/publish and detached-store recovery preserve the exact mode; no inference is used.
6. Any `workingDraft` structural or value change clears `previewImpact`; Save continues to request a fresh preview before applying.

### Fix-round RED → GREEN

- RED command: `xcrun swiftc Tests/MatrixSetupSourceTests.swift -o /tmp/MatrixSetupSourceTests && /tmp/MatrixSetupSourceTests`
  - Expected failure: `MatrixSetupView.swift must contain parentID`.
- GREEN source test: `Matrix setup source test passed`.
- GREEN persistence test: compiled and ran with exit 0, including weekly/fixed/custom model round trips and the detached recovery source contract.
- GREEN MatrixStore test: all prior 21 scenarios plus scenario 22 (`generation mode round trip`) passed.
- GREEN MatrixPeriodPolicy test: compiled and ran with exit 0.
- `plutil -lint DayTimeline.xcodeproj/project.pbxproj`: `OK`.
- Generic macOS and iOS builds both exited 0. The iOS build retains the unrelated orientation warning.

### Fix-round files changed

- `Views/MatrixSetupView.swift`
- `Views/MatrixView.swift`
- `Views/TasksView.swift`
- `Shared/Persistence/MatrixPersistentModels.swift`
- `Shared/Stores/MatrixStore.swift`
- `DayTimelineApp.swift`
- `Tests/MatrixSetupSourceTests.swift`
- `Tests/MatrixPersistenceTests.swift`
- `Tests/MatrixStoreTests.swift`

No additional persistence store or schema container was created: the two defaulted mode fields were added only to the existing synchronized/combined `PersistedMatrix` model.

## Fix Round 2

### Findings resolved

1. The explicit row and custom-period reorder buttons now use `.buttonStyle(.borderless)`, so a button interaction remains independent inside a Form row on both platforms.
2. Generated weekly/fixed periods are normalized against the draft's existing periods. Exact matching ranges reuse their IDs; when a boundary changes, the same stable position is reused when available. Thus a name-only generated-mode edit preserves all period identities, reports a zero preview impact, and leaves Matrix Item placement identities unchanged.
3. The Task 5 source test was first run unchanged and failed because its old blanket ban rejected `matrixStore.refresh()`. It now permits only the explicit Retry button closure, while continuing to reject view-local flags, `.task`, and `.onAppear` refresh paths.
4. Detached recovery now inserts a Matrix and then copies `periodGenerationModeRawValue` and `periodFixedDayCount` directly, preserving raw CloudKit values without computed-accessor normalization. The computed accessor still safely falls back for invalid fixed-day counts.

### Fix-round RED → GREEN

- RED command: `xcrun swiftc Tests/TasksMatrixSurfaceSourceTests.swift -o /tmp/TasksMatrixSurfaceSourceTests && /tmp/TasksMatrixSurfaceSourceTests`
  - Old-test failure: `MatrixView.swift must not own matrixStore.refresh()`.
- RED command: `xcrun swiftc Tests/MatrixSetupSourceTests.swift -o /tmp/MatrixSetupSourceTests && /tmp/MatrixSetupSourceTests`
  - Failure before the style fix: `MatrixSetupView.swift must contain .buttonStyle(.borderless)`.
- RED command: MatrixStore suite with the new scenario 23.
  - Failure before generated-ID normalization: scenario 23's name-only preview assertion failed.
- GREEN outputs: `Tasks matrix surface source test passed`; `Matrix setup source test passed`; MatrixStore scenarios 1–23 passed.
- MatrixPeriodPolicy and MatrixPersistence suites compiled and ran with exit 0; MatrixPersistence now checks raw recovery assignments and fixed-day fallback behavior.
- `plutil -lint DayTimeline.xcodeproj/project.pbxproj`: `OK`.
- Generic macOS and iOS builds exited 0. iOS retains the unrelated orientation warning.

### Fix-round files changed

- `Views/MatrixSetupView.swift`
- `Shared/Stores/MatrixStore.swift`
- `DayTimelineApp.swift`
- `Tests/TasksMatrixSurfaceSourceTests.swift`
- `Tests/MatrixSetupSourceTests.swift`
- `Tests/MatrixPersistenceTests.swift`
- `Tests/MatrixStoreTests.swift`

### Self-check

- The normalizer uses half-open `startDate` / `endDateExclusive` comparisons only; no `DateInterval` end-point semantics were introduced.
- Retry remains a user button action only. There is no MatrixView `.task`, `.onAppear`, auto-refresh state, or local refresh flag.
- Recovery preserves raw mode fields exactly and creates no new persistence store or model container.

## Fix Round 3

### Finding resolved

The original generated-period normalizer applied its positional fallback while scanning generated periods. A newly inserted leading period could therefore consume an old ID before a later generated period had a chance to claim its exact matching range. The normalizer now works in two deterministic passes:

1. It reserves IDs for every exact half-open `startDate` / `endDateExclusive` match across the whole generated sequence.
2. Only unmatched generated periods may choose an unreserved fallback, preferring greater half-open overlap, then nearest stable position, then the existing deterministic period ordering. If none remains, the generated UUID is retained.

### TDD evidence

- RED command: MatrixStore suite with new scenario 24 (`generated extension identity`).
  - Current one-pass implementation failed at scenario 24's leading-extension assertion: the new leading week shifted old IDs instead of preserving exact ranges.
- GREEN: MatrixStore scenarios 1–24 passed after the two-pass reservation implementation. Scenario 24 covers a weekly Matrix with items, a leading one-week extension, zero preview impact, unchanged exact IDs and placements, no extra structural transition, and a trailing extension preserving all old IDs.
- GREEN: `TasksMatrixSurfaceSourceTests` and `MatrixSetupSourceTests` passed.
- GREEN: MatrixPeriodPolicy and MatrixPersistence suites compiled and ran with exit 0.
- `plutil -lint DayTimeline.xcodeproj/project.pbxproj`: `OK`.
- Generic macOS and iOS builds exited 0. The iOS build retains the unrelated orientation warning.

### Fix-round files changed

- `Shared/Stores/MatrixStore.swift`
- `Tests/MatrixStoreTests.swift`

### Self-check

- Exact reservations are made globally before any fallback can reuse an existing ID.
- The new overlap calculation uses only half-open timestamps and does not introduce `DateInterval` endpoint semantics.
- No persistence store, schema container, or CloudKit-backed user data was created or launched.

## Fix Round 4

### Coverage gap closed

Scenario 24's trailing-extension branch now creates a real Matrix Item in an existing generated Period and snapshots the old Period IDs, source Period range, item Period ID/range, and transition count. It then extends the Matrix end to add one trailing Period and verifies:

- preview reports `movedItemCount == 0` and `needsPlacementItemCount == 0`;
- every existing Period ID remains in the same order and exactly one trailing Period is added;
- the item's Period ID and half-open placement range remain unchanged after apply; and
- apply adds no transition.

The fixture compares placement with the actual generated Period snapshot. This avoids assuming that the fixed test epoch is already local midnight: weekly generation intentionally normalizes draft dates with `Calendar.current.startOfDay`.

### Verification

- No RED was manufactured because this round closes a coverage gap without changing production behavior.
- The full `MatrixStoreTests` executable passed all 24 scenarios, including the strengthened trailing-extension branch.
- `MatrixSetupSourceTests` passed.
- `TasksMatrixSurfaceSourceTests` passed.
- `plutil -lint DayTimeline.xcodeproj/project.pbxproj` reported `OK`.
- No production source changed and no production bug was exposed. The successful generic macOS and iOS builds recorded in Fix Round 3 therefore remain applicable and were not rerun.

### Fix-round files changed

- `Tests/MatrixStoreTests.swift`
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-6-report.md`
