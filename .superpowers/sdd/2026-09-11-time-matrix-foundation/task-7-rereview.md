# Task 7 Fix Round 1 Re-review

## Scope

Strict read-only re-review of Fix Round 1 against `task-7-brief.md`, the Fix Round 1 appendix in `task-7-report.md`, `Views/MatrixGridView.swift`, and `Tests/MatrixGridSourceTests.swift`. No product code was changed and no broad test suite was rerun.

## Original findings

### Important — competing scroll-offset writers: ADDRESSED

- On macOS, `MatrixGridIOSPreferenceOffsetModifier` compiles to an unchanged `content` and therefore installs no preference callback (`Views/MatrixGridView.swift:449-460`). The only state writer is `MatrixGridMacScrollObserver.Coordinator.publish()` (`Views/MatrixGridView.swift:519-525`).
- On iOS, the macOS observer is excluded by `#if os(macOS)` (`Views/MatrixGridView.swift:291-294, 464-531`). The only writer is the named-coordinate preference modifier (`Views/MatrixGridView.swift:457-459`).
- The former iOS `UIViewRepresentable`, `UIScrollView`, `contentOffset` KVO, and asynchronous per-offset writer are absent. The remaining `DispatchQueue.main.async` calls at `Views/MatrixGridView.swift:472,478` are macOS attachment scheduling, not offset writers.
- Consequently, each platform has exactly one authoritative producer for the shared `scrollOffset`; top and left headers consume that same value at `Views/MatrixGridView.swift:346,367`. The previously identified cross-writer overwrite/jitter path is removed.

### Minor — macOS observer replacement and teardown: ADDRESSED

- Same-owner attachment is idempotent (`Views/MatrixGridView.swift:498`).
- A changed owner invokes `detach()` before storing the new scroll view or notification token (`Views/MatrixGridView.swift:499-507`).
- `detach()` removes and clears the token, origin, and weak owner (`Views/MatrixGridView.swift:510-517`).
- Both `dismantleNSView` and coordinator `deinit` call `detach()` (`Views/MatrixGridView.swift:481-483,528`). The notification callback captures the coordinator weakly (`Views/MatrixGridView.swift:507`), so it does not form a retention cycle.
- No remaining owner-swap or teardown path rises to Critical or Important severity.

### Minor — string-based source test: NOT ADDRESSED, non-blocking

`Tests/MatrixGridSourceTests.swift:14-100` remains a source-string contract rather than a runtime scroll/projection test. Fix Round 1 substantially strengthens it by excluding the iOS native/KVO path, counting the platform writers, and checking detach-before-replace, but it can still only establish source shape. This was an accepted non-blocking limitation in the original review and is not upgraded.

### Minor — projection freshness depends on parent reconstruction: NOT ADDRESSED, non-blocking

The projection remains computed into immutable properties in `MatrixGridView.init` (`Views/MatrixGridView.swift:194-243`). Fix Round 1 did not alter that design. The current production hierarchy still observes the same `CalendarStore` above the grid and reconstructs it, so this remains a reuse/encapsulation concern rather than a Task 7 blocker.

## New findings

### Critical

None.

### Important

None.

## Verification

The focused source test was rerun with an isolated compiler module cache and passed:

```text
Matrix grid source test passed
```

No full suite or build was rerun as part of this scoped re-review. The fresh macOS/iOS build and macOS 400-card smoke evidence remain recorded in `task-7-report.md:142-171`.

## Assessment

**PASS — Fix Round 1 addresses the original blocking finding.** The platform-specific offset ownership is now exclusive, the iOS KVO/async offset writer is gone, and macOS observer lifecycle cleanup covers owner replacement, dismantle, and deinitialization. No new Critical or Important issue was found.
