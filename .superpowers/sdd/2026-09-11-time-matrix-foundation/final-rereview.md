# Final Re-review — Time Matrix Final Fix Wave

## Scope and method

This is the one scoped, read-only re-review requested after the final fix wave. It
uses the seven exact Important findings and five Minor findings in
`final-review.md`, the claims and prior GREEN evidence in `final-fix-report.md`,
the binding design/plan, the progress ledger, and the cited current production
and test files. There is no Git diff, so no provenance claim is made beyond the
current fix surface. No broad suite was rerun and no narrow rerun was needed; the
remaining issues below are established directly by current control flow and test
scope.

## Important finding 1 — Imported structure conflicts

**Verdict: NOT ADDRESSED.**

The main recovery architecture is substantially present:

- `refresh` selects a deterministic root, reparents every Period, Row, Item and
  Transition, deletes only the extra roots, and saves all maintenance together
  (`Shared/Stores/MatrixStore.swift:72-120`, `1125-1164`, `194-203`). A failed
  save rolls the context back (`194-200`), so root consolidation itself is
  atomic; after a successful save the extra-root set is empty, so that portion
  is idempotent.
- Duplicate-category/overlap conflicts stop reconciliation and rollover
  (`Shared/Stores/MatrixStore.swift:121-143`). Projection uses grouped/reduced
  maps and rejects ambiguous rows or invalid Period sets rather than using a
  trapping unique-key dictionary (`Views/MatrixGridView.swift:123-153`), and the
  projection model publishes no cards while an edit-required conflict exists
  (`Views/MatrixGridView.swift:249-261`). `Repair in Edit` is wired to the shared
  editor (`Views/MatrixView.swift:207-209`, `273-287`).

However, imported placement validation remains incomplete and one repair path is
not idempotent:

1. A nonterminal imported Item with a valid row but `currentPeriodId == nil` is
   treated as having a valid Period because nil maps to `true`
   (`Shared/Stores/MatrixStore.swift:1182-1185`, `1252-1256`). It is therefore not
   moved to Needs Placement or surfaced as stale. Projection subsequently drops
   it because it requires a non-nil Period ID (`Views/MatrixGridView.swift:142-152`).
   A plausible mixed Cloud materialization can therefore still silently hide a
   Planned/Catch Up Item.
2. If a stale Item has no unique category row (zero or multiple matches), each
   refresh enters the repair block again, assigns the same nil row/status,
   advances `updatedAt`, and appends another structural-remap transition
   (`Shared/Stores/MatrixStore.swift:1181-1219`). There is no actual-change guard,
   so unresolved recovery causes repeated writes/history rather than being
   idempotent.
3. The two-context test refreshes the stale-row conflict once and immediately
   repairs it (`Tests/MatrixStoreTests.swift:1158-1226`); it does not repeat the
   unresolved refresh or cover the nil-Period/nonterminal case. The concurrent
   root test verifies Matrix, Item and Transition survival but not Row/Period
   survival, rollback, or a second idempotency pass
   (`Tests/MatrixStoreTests.swift:1228-1307`). The reparenting code supports those
   latter claims, but the behavioral test does not prove the full claim.

There is also a deterministic recovery-to-rollover gap shared with finding 4:
after a conflict spans a Period end, the boundary refresh deliberately emits no
rollover commands. Saving a duplicate-row-only repair calls
`applyConfigurationChange` and then snapshot reload only
(`Shared/Stores/MatrixStore.swift:270-378`, `1068-1082`;
`Views/MatrixView.swift:80-82`). With unchanged Periods, Root has no repair-state
hook that runs an immediate refresh (`Views/RootView.swift:242-263`). The already
expired Planned Item stays in its old Period until another lifecycle/import/
command refresh or the next scheduled Period end.

## Important finding 2 — Catch Up completion reversal

**Verdict: NOT ADDRESSED.**

The original Catch Up loss is fixed on the intended UI path: the pending card
captures the pre-completion Item, the reverse call passes that status
(`Views/MatrixView.swift:384-421`), the store persists Catch Up on `.reopened`
(`Shared/Stores/MatrixStore.swift:510-535`), and reconciliation reads the
transition's resulting status (`Shared/Stores/MatrixStore.swift:867-881`). The
store test proves Catch Up -> completed -> reopened -> refresh remains Catch Up
(`Tests/MatrixStoreTests.swift:1309-1338`).

The fix is not terminal-safe, however. `setItemCompleted(... isCompleted: false)`
does not require the current status to be `.completed`
(`Shared/Stores/MatrixStore.swift:510-529`). Reconciliation treats any later
`.reopened` as defeating the newest terminal transition, including `.skipped`
(`Shared/Stores/MatrixStore.swift:849-856`, `1035-1049`). The existing behavioral
test explicitly encodes `skipped -> imported reopened -> planned` as expected
(`Tests/MatrixStoreTests.swift:294-327`), even though Reopened is the ten-second
completion reversal and Skip has no reopen UI. A stale-device Reopened arriving
after a newer Skip can therefore resurrect deliberately abandoned work. This is
the unsafe terminal reopen called out for special scrutiny.

The source contract proves call ordering, not a 9.9-second UI reversal
(`Tests/MatrixInteractionSourceTests.swift:20-70`); the focused store test is good
behavioral proof of prior-status persistence, but it does not cover this invalid
terminal sequence.

## Important finding 3 — Terminal structural remap consistency

**Verdict: ADDRESSED.**

Configuration remapping selects placement independently and preserves Completed
or Skipped as the resulting status (`Shared/Stores/MatrixStore.swift:740-829`).
Apply writes placement, status and a structural-remap transition in the same save
(`Shared/Stores/MatrixStore.swift:289-377`), while refresh takes status from the
terminal/reopen timeline and applies terminal-compatible placement history
without demotion (`Shared/Stores/MatrixStore.swift:832-943`, `974-1033`).

The behavioral test checks both Completed and Skipped immediately after Apply and
again after refresh, including cleared placement and completedAt semantics
(`Tests/MatrixStoreTests.swift:1341-1369`). Status, placement and history agree on
the reviewed paths.

## Important finding 4 — Active-app boundary rollover

**Verdict: NOT ADDRESSED.**

The normal active-scene scheduler is correctly shaped: Root owns one task
(`Views/RootView.swift:25`), cancels before every schedule, uses the strictly
future Period end, refreshes once on wake, and schedules the next end
(`Views/RootView.swift:998-1028`; `Shared/Utils/MatrixRolloverPolicy.swift:84-102`).
Appearance, command completion, scene activation/deactivation, Period changes,
time-zone changes and successful imports all refresh/reschedule or cancel in the
expected direction (`Views/RootView.swift:203-290`). The strict `> now` selection
avoids an equality zero-delay loop, and a gap does not itself create a busy loop.

It is still incomplete for a conflict that pauses maintenance at the boundary.
As detailed under finding 1, Edit can clear the conflict without any immediate
`refresh(now:)`; a duplicate-row-only repair also leaves the Period array
unchanged, so the Period `onChange` does not fire. The one task has already moved
on to the next end. Thus an app that remains active can retain expired Planned
items for an entire Period after repair, violating the automatic Catch Up result.

The new executable test exercises only pure end-date selection/delay
(`Tests/MatrixBoundaryRefreshPolicyTests.swift:5-37`). It does not instantiate a
scheduler or behaviorally verify task replacement, cancellation, scene/time-zone
rescheduling, conflict pause/resume, or a controlled wake. The source-literal
checks in `Tests/MatrixGridSourceTests.swift:133-164` are wiring guards, not the
controllable-clock boundary test requested by the original finding.

## Important finding 5 — Current Period navigation and row collapse

**Verdict: NOT ADDRESSED.**

The one-scroll-owner implementation, explicit Current Period action, header/cell
highlight and collapse toggle are present
(`Views/MatrixGridView.swift:401-499`, `519-570`). The Show less path actually
removes the expanded row ID (`438-443`, `554-560`), and the isolated smoke in the
fix report is useful behavioral evidence for expand/collapse and a static current
column.

Current Period state is not time-driven across an allowed gap. The grid derives
it from `Date.now` only when SwiftUI happens to re-evaluate body
(`Views/MatrixGridView.swift:401-403`), while the sole Matrix boundary task wakes
only at Period end dates (`Shared/Utils/MatrixRolloverPolicy.swift:84-102`). With
Periods `[0,7)`, `[7,14)`, and `[18,21)`, an app active in the day-14-to-18 gap
sets Current Period to nil at day 14 and schedules day 21, not the next Period
start at day 18. The policy test explicitly locks that schedule
(`Tests/MatrixBoundaryRefreshPolicyTests.swift:6-23`). At day 18 there is no
guaranteed state change, so the header can remain unhighlighted and the button
disabled for the entire Period. Gaps are binding behavior
(`docs/superpowers/specs/2026-09-11-time-matrix-foundation-design.md:70`), so the
static smoke/pure lookup test does not prove live navigation correctness.

Collapse is addressed; live Current Period navigation is not.

## Important finding 6 — Generated Period title overrides

**Verdict: ADDRESSED.**

Weekly/fixed preview rows expose editable title bindings
(`Views/MatrixSetupView.swift:269-300`). Before persistence, generated ranges are
stabilized against the draft's Periods (`Views/MatrixSetupView.swift:302-319`;
`Shared/Stores/MatrixStore.swift:663-704`). Stabilization reserves every exact
range match before considering overlap fallbacks, then carries both stable ID and
title only from an unreserved Period (`Shared/Utils/MatrixPeriodPolicy.swift:78-128`),
which prevents a new leading/trailing range from stealing a later exact match.

The store behavior test covers name-only preservation, stable IDs, trailing
extension with a default title only for the new range, and refresh persistence
(`Tests/MatrixStoreTests.swift:949-968`). Earlier identity coverage also exercises
leading and trailing extensions (`Tests/MatrixStoreTests.swift:912-946`). The
implementation supplies the missing UI binding and the persistence algorithm is
sound for the reviewed extension cases.

## Important finding 7 — Incremental projection/rendering/cache

**Verdict: NOT ADDRESSED (merge-blocking).**

Two useful pieces were added: the model is a `@StateObject` owned above the grid
(`Views/MatrixView.swift:18-20`), and the reusable cache sorts only cells whose
entry value or cell changed (`Shared/Utils/MatrixPresentationPolicy.swift:68-119`).
The revision key includes Matrix configuration, Matrix Items, DDL revision,
pending tokens and conflict state (`Views/MatrixView.swift:309-318`;
`Views/MatrixGridView.swift:216-222`). Root also bumps the DDL revision on a
system time-zone notification (`Views/RootView.swift:255-262`;
`Shared/Stores/CalendarStore.swift:64-66`).

The original incremental-rendering requirement is nevertheless still unmet:

1. Every revision still regenerates DDL occurrences for the complete Matrix
   interval and loops over every Item and occurrence
   (`Views/MatrixGridView.swift:75-112`, `142-207`, `249-269`). The cache receives
   a fully rebuilt flat entry list; it avoids most *sorts* but does not make
   projection incremental.
2. Reconciliation rebuilds the complete ID map and scans the union of all IDs
   (`Shared/Utils/MatrixPresentationPolicy.swift:85-104`). The observable model
   then publishes one whole `descriptorsByCell` dictionary
   (`Views/MatrixGridView.swift:270-279`), invalidating the observing grid as a
   whole (`Views/MatrixGridView.swift:332-405`). There is no per-cell/row publisher
   or equatable boundary proving that only the changed cell/row redraws.
3. The pinned top and left layers still use eager `HStack`/`VStack` over every
   Period and Row (`Views/MatrixGridView.swift:519-578`), despite the binding
   requirement to create only visible row/Period views
   (`docs/superpowers/specs/2026-09-11-time-matrix-foundation-design.md:258-269`).
4. `isOverdue` is computed from `now` inside projection
   (`Views/MatrixGridView.swift:194-203`), but the revision key contains no clock
   or due-boundary revision. In a long Period, an unchanged DDL can cross its due
   time while the app stays active and retain a stale non-Overdue card until an
   unrelated Matrix/DDL/pending/conflict/time-zone update. Time-zone invalidation
   is wired, but time progression itself is not.
5. The executable test exercises only the generic cache with `String` values and
   counts sorts (`Tests/MatrixGridProjectionCacheTests.swift:11-42`). It does not
   execute `MatrixGridProjectionModel`, DDL occurrence generation, pending-card
   restoration, revision gating, SwiftUI invalidation, or scrolling. The source
   test only checks literals (`Tests/MatrixGridSourceTests.swift:20-74`), and the
   prior 20x20 smoke verifies visibility/alignment rather than the required body-
   invalidation diagnostics. The plan explicitly required diagnostics showing no
   full-grid invalidation on one-card change
   (`docs/superpowers/plans/2026-09-11-time-matrix-foundation.md:717-719`).

Therefore checkbox interaction no longer performs grid-wide *sorting*, but it
still performs a grid-wide projection/diff and whole-dictionary publication; the
large-Matrix affected-cell/row contract remains unproven and materially
unimplemented. Because incremental rendering/performance is an explicit
first-phase requirement, this remains merge-blocking rather than a polish item.

## Minor dispositions

1. **Overdue DDL presentation — PARTIALLY ADDRESSED.** The descriptor and visible
   `Overdue` label exist (`Views/MatrixGridView.swift:29`, `194-203`, `861-865`),
   but time crossing alone does not revise the projection, so the label can be
   stale. This is included in Important finding 7 rather than raised twice.
2. **Exact edit-impact counts — ADDRESSED.** Counts require an actual remap,
   recognize row-only movement, and count only newly entering Needs Placement
   (`Shared/Stores/MatrixStore.swift:710-738`); the behavioral cases are at
   `Tests/MatrixStoreTests.swift:970-995`.
3. **Cell context-menu Add — ADDRESSED.** The cell has both the overlay button and
   an Add context action (`Views/MatrixGridView.swift:789-805`).
4. **Chronological future targets — ADDRESSED.** Later targets are filtered and
   sorted by date, with deterministic ties
   (`Shared/Utils/MatrixPresentationPolicy.swift:131-153`), and conflicting
   display order is covered behaviorally
   (`Tests/MatrixGridProjectionCacheTests.swift:44-60`).
5. **Visible Matrix name — ADDRESSED.** The configured surface renders the saved
   name (`Views/MatrixView.swift:181-186`).

## Test-quality conclusion

The store tests for prior-status restoration, terminal remap, generated titles
and edit-impact counts are genuinely behavioral. The two-context conflict tests
are useful but omit repeated unresolved refresh and nil-Period nonterminal
materialization. Current/collapse has a useful isolated smoke but no live gap
transition. The boundary executable tests only the pure date policy. The cache
executable proves changed-cell sort accounting for the generic cache, not actual
projection or SwiftUI invalidation. Source tests remain wiring guards.

The already recorded broad GREEN suite/builds were not rerun, because the
identified residuals are not compile failures and the requested evidence already
establishes them.

## New breakage

No new Critical issue was found. With no Git diff, no separate Important issue
can be safely attributed as newly introduced outside the seven reviewed fix
areas. The unsafe Skip reopening, conflict-repair maintenance gap, live Current
Period gap, and non-incremental projection are classified against original
findings 2, 1/4, 5 and 7 respectively rather than double-counted as new issues.

## Final verdict

**RESIDUAL FINDINGS.** Original findings **1, 2, 4, 5 and 7 are NOT ADDRESSED**;
findings **3 and 6 are ADDRESSED**. There are no new Critical findings and no
separately attributable new Important finding, but the residual Important issues
remain merge-blocking—most notably unsafe imported placement recovery, unsafe
terminal reopening, rollover not resuming immediately after conflict repair,
stale Current Period state across gaps, and the still grid-wide projection/
publication path.
