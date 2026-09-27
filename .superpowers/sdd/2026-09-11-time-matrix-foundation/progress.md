# SDD ledger — plan: docs/superpowers/plans/2026-09-11-time-matrix-foundation.md

## Preflight

- Ruling: This checkout has no Git metadata. Do not initialize Git. Task reviews will use the task brief, implementer report, exact changed-file list, focused source inspection, and recorded test evidence instead of commit-range review packages. Cost if wrong: reviewers may see less historical context, so each task report must enumerate every changed file and preserve RED/GREEN evidence.
- Ruling: Tasks run strictly in plan order because later tasks consume earlier public types and several tasks edit the same Xcode project/integration files. Cost if wrong: parallel edits could overwrite project entries or build against incomplete interfaces.

| Task | Shared file or interface | Producer | Consumers | Ruling |
| --- | --- | --- | --- | --- |
| 1 | Matrix domain snapshots/enums | Task 1 | Tasks 2, 4, 6-9 | Public names and half-open date semantics are frozen after Task 1 review. |
| 1-8 | `DayTimeline.xcodeproj/project.pbxproj` | Tasks 1-8 incrementally | Main target builds | Each task must preserve prior additions and verify project-file syntax via a focused build or parse. |
| 2 | Placement, rollover, presentation policies | Task 2 | Tasks 4, 7-9 | Policies remain Foundation-only and deterministic. |
| 3 | Persistent Matrix models and synchronized schema | Task 3 | Tasks 4, 9 | Add to the existing synchronized configuration only; no new container or store name. |
| 3,5,9 | `DayTimelineApp.swift` | Tasks 3, 5, 9 | Store recovery/injection/refresh | Later tasks preserve schema and recovery changes from Task 3. |
| 3 | `CalendarStore.resetAllDataForDevelopment()` | Task 3 | Development reset | Matrix records are included without changing ordinary Calendar behavior. |
| 4 | `MatrixStore` mutation and reconciliation API | Task 4 | Tasks 5-9 | Later UI tasks call the reviewed API rather than duplicating persistence logic. |
| 5,9 | `RootView.swift` | Tasks 5, 9 | Tasks/refresh integration | Task 9 extends, not replaces, Task 5 injection. |
| 5 | `TasksView.swift` DO/Matrix switch | Task 5 | End-to-end UI | Existing DO implementation stays intact behind the DO case. |
| 5-9 | `MatrixView.swift` | Task 5, extended by 6-9 | Matrix surface | Each task owns only its planned state/sheet/integration additions. |
| 6 | `MatrixSetupView` | Task 6 | Matrix creation/edit | Setup and Edit share one draft-based surface. |
| 7-8 | `MatrixGridView` | Task 7, extended by 8 | Matrix presentation/interactions | One two-axis scroll remains the only scrolling surface. |
| 8 | Item detail and Needs Placement views | Task 8 | Task 9 verification | DDL cards keep Deadline as source of truth; Matrix Item mutations use MatrixStore. |
| 9 | Refresh and conflict reconciliation | Task 9 | Final app | Cached UI must not be replaced by a full-screen spinner during refresh. |

Task 1: dispatched
Task 1: Ruling: remove `MatrixPeriodSnapshot.dateInterval` even though Task 2 pseudocode references it; Foundation `DateInterval` treats its end as contained and adjacent intervals as intersecting, which violates the binding half-open-range rule. Task 2 must calculate overlap from explicit start/end-exclusive fields. Cost if wrong: Task 2 code needs a small adaptation from the pseudocode.
Task 1: Ruling: retain `MatrixEditImpact`; the global file-structure contract assigns edit-impact types to `MatrixDomain.swift`, and Task 4's specified `previewConfigurationChange` return type consumes it. Cost if wrong: one small domain type exists before its first runtime consumer.
Task 1: minor (deferred): RED evidence includes module-cache and standalone `@main` compiler noise, although the expected missing-symbol failure is recorded.
Task 1: fix round 1/5 (2 addressed, 0 open; commits N/A)
Task 1: complete (commits N/A, review clean)
Task 2: dispatched; carries forward the ruling to calculate half-open overlap from explicit snapshot bounds rather than Foundation `DateInterval`.
Task 2: minor (deferred): rollover-key test derives its expected value through the production helper instead of independently locking the serialized format.
Task 2: minor (deferred): rollover key includes a fixed namespace prefix in addition to the four dynamic fields.
Task 2: minor (deferred): RED/GREEN report states results but does not preserve raw exit-status lines or compiler/build tails.
Task 2: complete (commits N/A, review clean)
Task 3: dispatched
Task 3: first dispatch failed before edits because the selected agent hit its usage limit; retrying with a fresh implementer on the same brief.
Task 3: fix round 1/5 (1 addressed, 0 open; commits N/A)
Task 3: complete (commits N/A, review clean)
Task 4: dispatched
Task 4: fix round 1 implementer hit usage limit after partial code/test changes and before report/verification; a fresh implementer is taking ownership of the same open findings and must audit the partial state.
Task 4: fix round 1/5 (4 original findings addressed, 2 new Important findings open: terminal placement edits can be reverted; nil destination can erase terminal status; commits N/A)
Task 4: fix round 2/5 (2 addressed, 1 new Important open: reopening retroactively applies an automatic Catch Up that occurred while terminal; commits N/A)
Task 4: fix round 3/5 (1 addressed, 0 open; commits N/A)
Task 4: complete (commits N/A, review clean)
Task 5: dispatched
Task 5: Ruling: because Task 5 requires a buildable empty/setup state but Task 6 owns the real `MatrixSetupView.swift`, Task 5 may include a minimal file-private `MatrixSetupView` bridge inside `MatrixView.swift`; Task 6 must remove it when creating the full view. Cost if wrong: one temporary private type is replaced in the immediately following task.
Task 5: Ruling: Task 5 may minimally extend `MatrixStore` with real load/refresh/error publication and cache-preserving fetch-failure behavior, because its required Matrix top-level state cannot be truthful using view-local flags alone. Cost if wrong: one integration-facing store contract is added after Task 4 review and must receive scoped review here.
Task 5: minor (deferred): configured toolbar is currently also shown in Loading/Setup and must be fixed in the same round if touched.
Task 5: minor (deferred): manual DO switch/relaunch restoration has not yet been exercised.
Task 5: minor (deferred): Matrix load/error source test is string-contract based rather than a direct state-lifecycle behavior test.
Task 5: fix round 1/5 (2 Important and 1 toolbar minor addressed, 0 open; commits N/A)
Task 5: complete (commits N/A, review clean)
Task 6: dispatched; must remove Task 5's file-private setup bridge.
Task 6: first implementer was interrupted after creating only the source test and then making no progress or responding to status requests; a fresh implementer is auditing and taking ownership.
Task 6: Ruling: persist the exact Period generation mode on `PersistedMatrix` with CloudKit-compatible defaults and copy it in detached-store recovery rather than inferring it from Period shapes. Cost if wrong: Task 6 expands into the reviewed Task 3/4 integration files, but avoids silently changing an intentionally custom schedule that happens to resemble a fixed cadence.
Task 6: minor (deferred): preview impact remains visible after draft changes and should be invalidated during this fix round.
Task 6: minor (deferred): initial report lacks exact verification commands and raw outputs; fix-round report must include them.
Task 6: fix round 1/5 (4 findings addressed, 4 open: reorder buttons not independently reliable; generated Period IDs unstable; Task 5 source test rejects Retry; recovery normalizes raw mode/count; commits N/A)
Task 6: fix round 2/5 (3 addressed, 1 Important open: positional fallback steals IDs before later exact-range matches during boundary extension; commits N/A)
Task 6: fix round 3/5 (algorithm addressed, 1 verification gap open: trailing extension lacks item placement and transition-count assertions; commits N/A)
Task 6: fix round 4/5 (verification gap addressed, 0 open; commits N/A)
Task 6: complete (commits N/A, review clean)
Task 7: dispatched
Task 7: minor (deferred): grid source test is primarily string-contract based and does not execute DDL projection edge cases.
Task 7: minor (deferred): MatrixGridView initializer projection freshness relies on observed parent reinvocation; consider an explicit revision input if the view is reused independently.
Task 7: fix round 1 open: scrollOffset has competing Geometry and native observer writers; macOS observer replacement may leak its prior token.
Task 7: fix round 1/5 (platform-exclusive offset ownership and observer cleanup addressed, 0 open; commits N/A)
Task 7: complete (commits N/A, scoped re-review clean)
Task 8: dispatched
Task 8: first reviewer hit its usage limit before producing a review; retrying with a fresh read-only reviewer against the same exact task package.
Task 8: minor (deferred): no wall-clock SwiftUI automation at the 9.9/10-second boundary; exact delay, token ownership, and persistence reversal are covered structurally and by policy/store tests.
Task 8: complete (commits N/A, review clean)
Task 9: dispatched
Task 9: minor (deferred): acceptance walkthrough steps 4-10 were not all manually exercised; automated source/policy/store coverage is recorded, and the plan's manual Step 6 remains unchecked.
Task 9: complete (commits N/A, task review clean)
Final review: first reviewer hit its usage limit before producing a report; retrying the same whole-feature review with a fresh most-capable available reviewer.
Final review: 0 Critical, 7 Important open — imported structure conflicts are unsafe; Catch Up reopen loses status; terminal items are demoted during remap; no active-boundary rollover; current-Period navigation and row collapse are missing; generated Period titles are not editable/preserved; projection/sorting lacks incremental caching.
Final fix wave: dispatched as one coordinated TDD pass, per final-review process.
Final: Ruling: concurrent Matrix roots are deterministically consolidated into the oldest stable root, all child rows/Periods/items/transitions are reparented in one save, and no Matrix-management UI is introduced — this preserves every user record while restoring the phase-one single-Matrix invariant — cost if wrong: the surviving Matrix name is the deterministic root's name rather than the concurrently created name.
Final: fixed imported structure conflict recovery — two real-ModelContext scenarios RED on missing conflict recovery, then GREEN with duplicate-category/overlap validation, stale-placement repair, atomic root consolidation, maintenance pause, and editable conflict state; focused MatrixStore suite 29/29 scenarios.
Final fix wave: Ruling: resolve concurrent imported Matrix roots by deterministic, idempotent consolidation into one root while preserving all child records; for duplicate-category or overlapping-Period ambiguity, suspend rollover/projection, publish an actionable conflict, and use existing Matrix Edit for repair rather than adding general multi-Matrix management. Cost if wrong: conflict recovery may need a dedicated user-facing merge chooser later, but this avoids crashes, silent routing, and scope expansion now.
Final fix wave: original fixer completed implementation and reported 7/7 focused GREEN plus all 12 Matrix/source tests, two regressions, and fresh macOS/iOS builds GREEN, then hit its usage limit before final plutil/self-test/report. A fresh verifier is auditing the saved code and rebuilding the missing evidence/report; no implementation is being silently assumed complete.
Final re-review: findings 3 and 6 addressed; findings 1, 2, 4, 5, and 7 remain open; no new Critical finding.
Final re-review: Ruling: imported recovery still has real load-bearing gaps for nil Period placement, repeated unresolved structural-remap transitions, and immediate rollover after conflict repair. Cost if wrong: an additional repair phase may be unnecessary, but accepting it could silently hide items or grow duplicate history.
Final re-review: Ruling: completion reopen must never override a newer Skip; the current generic reopened transition is a real load-bearing terminal-state defect. Cost if wrong: tightening precedence could reject an intended but currently unavailable Skip-reopen workflow.
Final re-review: Ruling: active-boundary scheduling must resume immediately after conflict repair and account for future Period starts across gaps; the current end-only scheduler is incomplete. Cost if wrong: added wake scheduling may be unnecessary complexity, but without it Catch Up and Current Period can remain stale while the app stays active.
Final re-review: Ruling: Current Period live state across gaps remains a binding UI gap even though static navigation/collapse now works. Cost if wrong: a follow-up timer/revision adds lifecycle complexity for a state users may rarely observe.
Final re-review: Ruling: the sort cache and 20x20 smoke improve performance but do not satisfy the binding affected-cell incremental projection/publication requirement; treat it as load-bearing because earlier user feedback made smoothness a core requirement. Cost if wrong: a larger projection-model refactor may be disproportionate for the current 20x20 scale.
Final review status: not complete; one allowed final fix wave and scoped re-review are exhausted, so these five load-bearing residuals must be surfaced rather than silently parked.
Paused by user: preserve the five residual Matrix findings and switch temporarily to diagnosing cross-device focus-timer ending, duplication, and synchronization latency. Resume Matrix only after the user returns to it.
Resumed by user: 2026-09-20, after the cross-device focus-timer fix was verified.
Final residual fix: imported Planned/Catch Up items with a missing Period now enter Needs Placement, and repeated unresolved refreshes no longer append duplicate structural-remap history or advance `updatedAt` without a real change. RED: MatrixStore scenario 34 failed at the missing-Period assertion; GREEN: MatrixStore scenarios 1-36 exit 0.
Final residual fix: `.reopened` is valid only as reversal of Completed, never as reversal of Skipped; both direct mutation and imported-transition reconciliation preserve a newer Skip. RED: MatrixStore scenario 35 and the former skipping expectation failed; GREEN: MatrixStore scenarios 1-36 exit 0.
Final residual fix: Matrix edit repair performs an immediate same-instant refresh, while boundary scheduling now wakes at both Period starts and ends. This resumes Catch Up after conflict repair and keeps Current Period live across custom gaps. RED: boundary policy expected day 18 but produced day 21; Matrix source contract lacked the repair refresh. GREEN: boundary and Matrix grid source executables exit 0.
Final residual fix: MatrixStore publishes exact changed Item IDs; the projection cache gained mutation-based upsert/remove; Matrix projection separates item, DDL, pending-completion and minute-clock invalidation; cells and rows publish through stable per-cell/per-row observable state; row/Period layers use lazy stacks. RED: changed-item and cell-state contracts did not compile/failed, and mutation cache API was absent. GREEN: MatrixStore scenarios 1-36, projection cache, and grid source tests exit 0.
Final verification: all 12 Matrix/source executables exit 0; fresh macOS build `/tmp/DayTimelineMatrixResumeMac3` exit 0; fresh generic iOS Simulator build `/tmp/DayTimelineMatrixResumeIOS` exit 0.
Final review: self-review only because current session rules prohibit unrequested subagent dispatch. No additional Critical/Important defect found in the five repaired paths. Isolated visual smoke launch succeeded, but the Mac was locked, so visual inspection was not claimed.
Final status: the five previously load-bearing residual findings are addressed in code and automated verification; manual visual acceptance remains to be done when the Mac is unlocked.
