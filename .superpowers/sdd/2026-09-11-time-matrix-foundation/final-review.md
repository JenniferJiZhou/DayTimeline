# Final Review — Time Matrix / Course Matrix Foundation (Tasks 1–9)

## Strengths

- The Matrix records are in the existing synchronized SwiftData configuration and the app constructs `CalendarStore` and `MatrixStore` from the same `container.mainContext`; there is no second Matrix container or database (`DayTimelineApp.swift:53-68`, `DayTimelineApp.swift:187-255`, `DayTimelineApp.swift:275-284`). Detached-store recovery and development reset include all five Matrix entities (`DayTimelineApp.swift:781-964`, `Shared/Stores/CalendarStore.swift:1017-1037`).
- The pure policies consistently implement half-open Period membership, gap support, overlap rejection, maximum-overlap remapping, deterministic ties, rollover keys, terminal visibility, and the ten-second delay (`Shared/Utils/MatrixPeriodPolicy.swift:3-85`, `Shared/Utils/MatrixPlacementPolicy.swift:8-68`, `Shared/Utils/MatrixRolloverPolicy.swift:21-79`, `Shared/Utils/MatrixPresentationPolicy.swift:21-64`).
- Local configuration mutations validate before editing, use one save, roll back on save failure, and preserve DDL/category storage on row, item, or Matrix deletion (`Shared/Stores/MatrixStore.swift:173-337`, `Shared/Stores/MatrixStore.swift:544-578`, `Shared/Stores/MatrixStore.swift:1056-1070`).
- Automatic rollover is same-item/idempotent, imported duplicate rollover keys are collapsed, and transition reconciliation has meaningful terminal/reopen protections (`Shared/Stores/MatrixStore.swift:61-170`, `Shared/Stores/MatrixStore.swift:824-1038`).
- The UI has the local `DO / Matrix` switch, cached-first refresh/error presentation, shared setup/edit surface, category-bound rows, item CRUD/migration/skip/delete, combined Needs Placement repair, one two-axis scroll owner, pinned overlays, four-card truncation, and occurrence-specific DDL completion (`Views/TasksView.swift:3-43`, `Views/MatrixView.swift:21-126`, `Views/MatrixSetupView.swift:69-211`, `Views/MatrixGridView.swift:54-190`, `Views/MatrixGridView.swift:276-414`, `Views/MatrixNeedsPlacementView.swift:13-188`).
- Repeating DDL completion correctly sends the displayed occurrence date to the original `CalendarStore`; Matrix does not maintain a second completion state (`Views/MatrixView.swift:311-347`, `Shared/Utils/DeadlineOccurrence.swift:9-18`, `Shared/Stores/CalendarStore.swift:736-766`).
- Refresh is wired to appearance, command completion, active-scene entry, and successful CloudKit imports while preserving cached snapshots on failure (`Views/RootView.swift:202-270`, `Shared/Stores/MatrixStore.swift:61-170`, `Shared/Stores/MatrixStore.swift:1135-1145`). The platform-specific scroll-offset ownership fix is sound (`Views/MatrixGridView.swift:499-580`).
- The phase exclusions remain excluded. There is no Session-linking behavior, AI/Course Plan import, multi-Matrix management UI, unscheduled drawer, priority/type UI, or completed-item display setting. The `session` source enum is only future-compatible storage (`Shared/Models/MatrixDomain.swift:11-14`).

## Issues — Critical

None.

## Issues — Important

### 1. Cloud-imported Matrix structure is not revalidated and can crash or route ambiguously

**Type:** Implementation defect and plan/test coverage defect.

**Evidence:** Local create/edit validates duplicate category bindings and overlapping Periods (`Shared/Stores/MatrixStore.swift:597-660`), but `refresh` fetches imported rows/Periods and immediately reconciles/rolls over without validating the configuration (`Shared/Stores/MatrixStore.swift:68-106`). Publication likewise accepts the fetched structure unchanged (`Shared/Stores/MatrixStore.swift:1121-1177`). `MatrixDeadlineProjection` then constructs a dictionary with `uniqueKeysWithValues` keyed by Life Category (`Views/MatrixGridView.swift:116-120`), which traps if two individually valid offline edits sync two different rows bound to the same category. Concurrent valid Period edits can similarly merge into overlapping Periods, after which date routing simply picks the first matching Period. A stale imported Matrix Item is only checked for a live Row ID, not that the row still has the item's category (`Views/MatrixGridView.swift:124-133`). Concurrent first-run creation is also admitted because `createMatrix` rejects only the same Matrix UUID (`Shared/Stores/MatrixStore.swift:173-178`), while a fresh process silently selects the oldest Matrix and hides the other graph (`Shared/Stores/MatrixStore.swift:1104-1118`).

**Why it matters:** Multi-device/offline use is a phase-one promise. Two locally valid edits can make the synced Matrix crash on open, route DDL to an arbitrary row/Period, show an item under the wrong category, or leave a second Matrix inaccessible without deleting the visible one.

**Fix:** Validate the complete imported Matrix structure before rollover/publication; handle duplicate category rows, overlaps, orphan/stale item rows, and multiple Matrix roots through an explicit deterministic conflict/recovery state rather than a trapping dictionary or silent selection. Projection dictionaries must be built defensively. Add two-context behavioral tests that merge same-category rows, overlapping Periods, stale row IDs/category mismatches, and concurrent first-run Matrices.

### 2. Reversing a completed Catch Up item restores `planned`, not its original state

**Type:** Implementation defect; the Task 8 plan/source test specified only a Boolean reopen call and missed the required state semantics.

**Evidence:** Every incomplete action writes `.planned` and a `.reopened` transition regardless of the item's pre-completion state (`Shared/Stores/MatrixStore.swift:469-489`). Reconciliation also hard-codes every reopen to `.planned` (`Shared/Stores/MatrixStore.swift:854-880`). The pending completion already retains the original item/card, but the reverse path discards that status and calls the Boolean API (`Views/MatrixView.swift:335-343`).

**Why it matters:** A yellow Catch Up card completed and unchecked within ten seconds permanently becomes an ordinary Planned card. This violates “restore the original appearance/state,” loses meaningful rollover state, and is not repaired while its current Period remains active.

**Fix:** Make reopen restore the captured prior nonterminal status (at least Planned versus Catch Up), persist that status in the `.reopened` transition, and have reconciliation honor the transition's resulting status. Add a behavioral test for Catch Up → completed → reopen, including refresh and the 9.9-second UI path.

### 3. A structural edit temporarily demotes completed/skipped items to Needs Placement, then refresh reverses it

**Type:** Implementation defect.

**Evidence:** Configuration remapping assigns `.needsPlacement` whenever a row or Period destination is missing before considering the current terminal status (`Shared/Stores/MatrixStore.swift:787-803`). `applyConfigurationChange` saves and publishes that status immediately (`Shared/Stores/MatrixStore.swift:307-327`, `Shared/Stores/MatrixStore.swift:1056-1070`). On the next `refresh`, terminal history becomes authoritative and changes the same item back to completed/skipped (`Shared/Stores/MatrixStore.swift:838-880`).

**Why it matters:** One successful atomic edit produces two observable states: a previously completed/skipped item can appear in the actionable Needs Placement badge, be manually placed as Planned, and then flip terminal again after lifecycle/Cloud refresh. The persisted materialization and transition history disagree until maintenance runs.

**Fix:** Decide terminal status and placement independently during configuration remap, as reconciliation already tries to do. Preserve completed/skipped state while updating or clearing placement, or introduce an orthogonal placement state if terminal items must retain a placement warning. Test completed and skipped items immediately after apply and again after refresh; both snapshots must agree.

### 4. Automatic Catch Up does not run when a Period boundary passes while the app remains active

**Type:** Plan defect leading to an implementation omission.

**Evidence:** `MatrixStore.refresh` is the only code that runs rollover (`Shared/Stores/MatrixStore.swift:61-155`). Root refreshes only on appearance, command URL completion, transition to active, and a successful Cloud import (`Views/RootView.swift:202-270`). There is no task/timer scheduled for the next `endDateExclusive`, and switching back to Matrix deliberately does not refresh.

**Why it matters:** A Mac can remain foreground for days. Items remain Planned in an expired Period indefinitely until an unrelated lifecycle/import/command event occurs, contrary to the requirement that an app running at the boundary roll over automatically; the foreground compensation path never fires because the scene never left active.

**Fix:** While active, schedule one store-level task for the next Period boundary, call `refresh(now:)` at that boundary, and reschedule after structure, clock/time-zone, and scene changes. Keep this out of individual cells and retain the existing idempotency key protection. Add a controllable-clock boundary test.

### 5. The grid omits the required current-Period navigation and cannot collapse an expanded row

**Type:** Plan defect and implementation omission.

**Evidence:** The top header renders only static Period titles and has no current-date state, highlight, scroll target, or return-to-current action (`Views/MatrixGridView.swift:200-230`, `Views/MatrixGridView.swift:363-382`). Expansion only inserts into `expandedRowIDs` (`Views/MatrixGridView.swift:217`, `Views/MatrixGridView.swift:295-301`); the only affordance is `+N more`, which disappears after expansion, with no path that removes the row ID (`Views/MatrixGridView.swift:619-625`).

**Why it matters:** Wide Matrices lack the specified orientation shortcut, and a large expanded row remains permanently expanded until the entire view is recreated. Both are binding main-grid behaviors, not optional polish.

**Fix:** Compute/highlight the Period containing now and add a ScrollViewReader/explicit “Current Period” action. When expanded, expose “Show less” (or make the control toggle) and remove that row from `expandedRowIDs`. Add behavioral UI coverage, not only source-literal checks.

### 6. Weekly/fixed Periods cannot keep user-defined titles

**Type:** Plan defect and implementation omission.

**Evidence:** The weekly/fixed setup UI renders generated Periods as read-only text (`Views/MatrixSetupView.swift:259-276`). Generation always creates `Week N`/`Period N` titles (`Shared/Utils/MatrixPeriodPolicy.swift:17-47`), and stabilization preserves only IDs, not existing titles (`Shared/Stores/MatrixStore.swift:685-733`). Consequently, editing and saving a generated Matrix overwrites any custom label such as `Recess Week`.

**Why it matters:** Custom Period titles are explicitly required independently of the generation mode. Users must give up weekly/fixed generation and rebuild the schedule as Custom just to name a week.

**Fix:** Store editable title overrides keyed by stable Period ID (or make generated preview rows editable), carry exact-range titles through stabilization, and generate defaults only for newly created ranges. Test name-only Matrix edits and boundary extensions with customized generated titles.

### 7. The promised incremental large-Matrix rendering/caching is not implemented

**Type:** Implementation defect and verification gap.

**Evidence:** Every reconstruction of `MatrixGridView` recomputes the complete Matrix-item/DDL projection across the whole Matrix interval (`Views/MatrixGridView.swift:232-265`). Pending completion is parent state passed into that initializer, so a checkbox interaction causes that reconstruction (`Views/MatrixView.swift:172-187`, `Views/MatrixView.swift:311-372`). Each visible cell then partitions, maps, hashes, and sorts its descriptors during `body` evaluation (`Views/MatrixGridView.swift:440-461`), while both pinned header layers eagerly instantiate every Period and every row (`Views/MatrixGridView.swift:363-403`). There is no persistent per-cell sorted cache or affected-cell invalidation. The task report explicitly did not obtain the planned Instruments/body-invalidation evidence; the string test checks topology, not invalidation behavior (`Tests/MatrixGridSourceTests.swift:20-45`).

**Why it matters:** Completion, reversal, migration, editing, or a CalendarStore publication can redo occurrence generation and grid-wide indexing, followed by repeated per-cell sorts. Lazy cell containers alone do not satisfy the binding requirements that affected interactions update only their cell/row and that large-cell sorting be cached.

**Fix:** Move projection/sorted cell output into a long-lived observable grid model keyed by explicit Matrix/Calendar revisions, cache descriptors per `(rowID, periodID)`, and invalidate only affected cells/rows. Make cards/rows equatable where useful and virtualize header content. Add an executable invalidation/performance regression and run the planned diagnostics on materially larger data.

## Issues — Minor

### 1. Hard Deadlines do not visibly preserve Overdue semantics

**Type:** Plan and implementation omission.

All deadline cards use the same icon/red styling and render only the title; the descriptor/card carries no overdue flag or label (`Views/MatrixGridView.swift:171-180`, `Views/MatrixGridView.swift:692-720`, `Views/MatrixGridView.swift:754-771`). The true due date is preserved and available in detail, so this is not a data defect, but the Matrix surface does not distinguish an overdue DDL from a future DDL. Carry `isOverdue`/due-date metadata into the descriptor and expose it visually and accessibly.

### 2. Edit-impact counts are not exact for row-only moves and can recount already-unplaced items

**Type:** Implementation defect.

`movedItemCount` only recognizes a changed Period ID, not a changed Row ID, and `needsPlacementItemCount` does not require `hasChange` (`Shared/Stores/MatrixStore.swift:663-682`). Rebinding a category to a replacement row can move cards while reporting zero moved; an already-unplaced item can be reported as newly affected. Count actual before/after cell changes and newly entering Needs Placement.

### 3. The auxiliary cell context-menu Add action is absent

**Type:** Plan defect and implementation omission.

The cell has the required overlay `+`, but no cell context menu (`Views/MatrixGridView.swift:602-653`); the only context menu belongs to Matrix Item cards (`Views/MatrixGridView.swift:719-745`). Add a cell-level `Add` context action without interfering with card menus.

### 4. “Future Period” choices are based only on display order

**Type:** Plan/spec mismatch.

Migration drops entries before the current `sortOrder` position but does not require a later date (`Views/MatrixGridView.swift:663-677`). Because custom Periods are reorderable independently of their ranges (`Views/MatrixSetupView.swift:279-301`, `Views/MatrixSetupView.swift:442-462`), this can offer a chronologically earlier Period as “next/future.” Define whether axis order or time controls the action; if “future” is temporal, filter by date as well as deterministic order.

### 5. Matrix name is editable but not shown on the configured Matrix surface

**Type:** Product-polish omission.

The configured header displays only sync/error status before the grid (`Views/MatrixView.swift:149-202`). Show the Matrix name so a rename has visible effect and future conflict/recovery UI has an identity anchor.

## Deferred-minor triage

- **Remain non-blocking evidence/report concerns:** Task 1 compiler/module-cache noise; Task 2 raw-exit/tail omissions; and the rollover-key test deriving its expected value through the production helper. The fixed namespace prefix is harmless because all dynamic identity fields remain present (`.superpowers/sdd/2026-09-11-time-matrix-foundation/progress.md:28-34`).
- **Already addressed:** configured-only toolbar, preview invalidation, reorder button reliability, generated ID reservation, raw generation-mode recovery, scroll-offset writer ownership/teardown, and trailing-extension coverage (`.superpowers/sdd/2026-09-11-time-matrix-foundation/progress.md:49-68`). They do not re-emerge in the final code.
- **Manual DO/Matrix restoration:** no longer a merge blocker by itself. `@AppStorage` is correctly local (`Views/TasksView.swift:8-17`), and the Task 9 isolated walkthrough exercised Matrix restoration. A populated-user-store DO comparison was intentionally avoided.
- **String-contract tests:** the previously deferred concern is partly **promoted** through Important issues 5 and 7: those tests pass while required collapse/current-Period behavior and incremental invalidation are absent. Projection freshness itself remains a minor encapsulation risk because the observed parent currently rebuilds the grid on `CalendarStore` publications (`Views/MatrixView.swift:4-6`, `Views/MatrixView.swift:170-197`), but an explicit revision/model would make that contract robust.
- **No 9.9/10-second wall-clock automation and incomplete walkthrough:** these remain verification limitations, not standalone defects (`docs/superpowers/plans/2026-09-11-time-matrix-foundation.md:877-891`). They do not cause the verdict; the Catch Up reversal defect is independently established by the store semantics. Manual steps 4–10 must still be completed after fixes.

## Requirements coverage

| Area | Coverage | Result |
| --- | --- | --- |
| DO / Matrix switch and local restoration | Segmented switch, one visible surface, `@AppStorage` | Covered |
| First-run setup and full Edit | Shared form, cancel, validation, impact/delete confirmation | Covered, except generated-title editing |
| Weekly / N-day / custom Periods and stable IDs | Half-open generation, gaps/overlap rules, two-pass ID stabilization | Covered, except custom generated titles |
| Category-bound rows and row deletion | Local uniqueness validation, category inheritance, item recovery, DDL preservation | Covered locally; unsafe after concurrent Cloud merge |
| Two-axis grid, pinned headers, 4 + N | One scroll owner, lazy cell stacks, pinned overlays, ordering, expansion | Partial: no current-Period navigation, no collapse, incomplete caching |
| DDL projection and original detail | Live source projection, repeating occurrence identity, original detail/edit/completion | Mostly covered; overdue presentation missing |
| Item create/edit/migrate/skip/delete | Store-backed actions and destructive item-only deletion | Covered |
| Exact reversible ten-second completion | Immediate persistence, per-card tokens, in-place pending UI, expiry | Partial: Catch Up reversal is wrong; wall-clock UI run absent |
| Needs Placement | Combined badge, category-safe item repair, DDL explanation/edit path | Covered in normal structure; imported invalid structure is unsafe |
| Rollover and migration history | Idempotent same-item rollover, manual transitions, long-inactive compensation | Partial: no active-boundary scheduler |
| Sync, recovery, cache, lifecycle | Same synced container, detached recovery, conflict history, cached-first errors, lifecycle hooks | Partial: configuration conflicts and multiple roots are not reconciled |
| Scope exclusions | Session rules, AI/Course Plan import, multi-Matrix UI, unscheduled drawer, completed setting | Correctly excluded |

## Assessment

**Not ready.** No Critical issue was found, and the persistence/policy foundation is strong, but the seven Important issues above are merge-blocking for the promised first phase. In particular, a normal multi-device configuration conflict can crash or ambiguously route the Matrix, Catch Up completion is not actually reversible to its prior state, rollover can remain stale while the app stays active, and several binding grid/setup/performance behaviors are missing. Fix those issues, add focused behavioral regressions, then complete the still-unchecked macOS interaction walkthrough before reassessment.

This final review was read-only apart from this report. Per instruction, no broad suite was rerun; conclusions come from direct code inspection against the binding design/plan, with prior reports treated only as navigation/evidence records.
