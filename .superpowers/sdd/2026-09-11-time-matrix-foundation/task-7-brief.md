### Task 7: Build the responsive Matrix grid and DDL projection

**Files:**
- Create: `Views/MatrixGridView.swift`
- Modify: `Views/MatrixView.swift`
- Modify: `Views/DeadlineDetailView.swift` only if a reusable presentation hook is required; otherwise leave it unchanged.
- Create: `Tests/MatrixGridSourceTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: Matrix snapshots, `CalendarStore.deadlineOccurrences(in:)`, `MatrixPlacementPolicy.periodID(for:periods:)`, and `MatrixPresentationPolicy.collapsedCards`.
- Produces: `MatrixGridView`, `MatrixCellDescriptor`, `MatrixDeadlineProjection`, and pinned-header offset preferences.

- [ ] **Step 1: Write grid source assertions**

Require one `ScrollView([.horizontal, .vertical])`, lazy row/cell containers, one top-header overlay, one left-header overlay, `+N more`, and no nested vertical `ScrollView` per Period. This catches the prior failure mode where adjacent pages owned independent vertical scroll positions.

- [ ] **Step 2: Verify RED**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/MatrixGridSourceTests.swift -o /tmp/MatrixGridSourceTests && /tmp/MatrixGridSourceTests
```

Expected: source test fails because the grid file is absent.

- [ ] **Step 3: Build cell descriptors outside SwiftUI body evaluation**

Create a pure projection step that indexes Matrix Items by `(rowID, periodID)`, asks `CalendarStore` for DDL occurrences only across the Matrix date interval, routes each DDL by Life Category and due date, and produces unresolved DDL reasons without mutating the DDL.

For repeating DDL, use `DeadlineOccurrence.id` so completion targets the exact occurrence. Filter normally completed DDL unless its ID is inside the view's pending-completion set.

- [ ] **Step 4: Implement one two-axis scroll surface**

Use a single two-axis `ScrollView` for all cells. Build rows with a `LazyVStack` and Period cells with a `LazyHStack`; place pinned headers in overlays whose offsets come from one named coordinate space. Keep constant column widths and a row height derived from collapsed/expanded state so grid lines align.

Do not synchronize two independent scroll views and do not load one SwiftUI page per Period.

- [ ] **Step 5: Implement cards, four-item cap, and expansion**

Render Hard Deadline before Catch Up before Planned. Default to four visible descriptors and show `+N more`; clicking it expands only the selected row. Keep completion-pending descriptors at their existing index for ten seconds.

Show the cell `+` only on hover for pointer platforms. On iOS, keep the same small `+` persistently visible in the cell corner because hover is unavailable. Ensure the button overlays content, remains clickable in a full cell, and has the accessibility label `Add item` on both platforms.

- [ ] **Step 6: Reuse the original DDL card flow**

Single-clicking a DDL opens `DeadlineDetailView` with the displayed occurrence. Its Edit action transitions to `EditDeadlineView` using the same deferred-sheet pattern already used in `CustomWeekComparisonView`. Do not build a Matrix-specific DDL editor.

- [ ] **Step 7: Run source tests, builds, and a scroll smoke test**

Populate at least 20 Periods, 20 rows, and 400 card descriptors in preview/debug data. Verify horizontal and vertical headers remain aligned, scrolling does not display a full-screen spinner, and Instruments/SwiftUI diagnostics do not show full-grid body invalidation when one card changes.

---

