### Task 8: Add Matrix Item detail, migration, completion reversal, and Needs Placement

**Files:**
- Create: `Views/MatrixItemDetailView.swift`
- Create: `Views/MatrixNeedsPlacementView.swift`
- Modify: `Views/MatrixGridView.swift`
- Modify: `Views/MatrixView.swift`
- Create: `Tests/MatrixInteractionSourceTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: all `MatrixStore` item mutation methods and existing DDL toggle methods.
- Produces: `PendingMatrixCompletion`, per-card cancellation tokens, Matrix Item create/edit/detail sheet, migration choices, skip, delete confirmation, and Needs Placement repair UI.

- [ ] **Step 1: Write interaction source assertions**

Require the exact delay source `MatrixPresentationPolicy.completedHideDelay`, per-item token dictionaries, `.strikethrough(isPendingCompletion)`, second-checkbox cancellation, `Next Period`, `Choose Period`, `Skip`, and `Needs Placement` labels. Assert no Matrix completion Undo banner string exists.

- [ ] **Step 2: Verify RED**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/MatrixInteractionSourceTests.swift -o /tmp/MatrixInteractionSourceTests && /tmp/MatrixInteractionSourceTests
```

Expected: missing views and interaction state cause test failure.

- [ ] **Step 3: Implement Matrix Item create/edit/detail**

The Add sheet requires Title and offers optional Note. It displays inherited row/category and Period read-only. Single-clicking a Matrix Item opens the same sheet in detail/edit mode. Trim whitespace and keep Save disabled for an empty title.

- [ ] **Step 4: Implement migration and terminal actions**

The card context menu offers:

```text
Move to Next Period
Choose Period…
Skip
Delete…
```

Do not offer migration for Hard Deadline. `Move to Next Period` selects the next sorted Period after the item's current Period; disable it when none exists. `Choose Period` lists only later Periods. Skip remains stored but hides immediately. Delete requires a destructive confirmation and deletes only the Matrix Item and its transitions, never a row, category, or DDL.

- [ ] **Step 5: Implement exact ten-second in-place completion behavior**

Before completing, capture the descriptor and index in `PendingMatrixCompletion`. Persist completion immediately, retain the captured card in the cell, and schedule a token-checked removal after 10 seconds:

```swift
let token = UUID()
pendingCompletions[id] = PendingMatrixCompletion(token: token, card: card, originalIndex: index)
scheduleRemoval(id: id, token: token, delay: MatrixPresentationPolicy.completedHideDelay)
```

While pending, render gray controls and strikethrough text. Clicking the same checkbox cancels the token; for a Matrix Item call `matrixStore.setItemCompleted(id:isCompleted:false,now:)`, and for a DDL call `calendarStore.toggleDeadlineCompletion(displayedDeadline)`. Each card owns an independent token. Relaunch does not reconstruct pending timers; already completed content stays hidden.

For repeating DDL, call `CalendarStore.toggleDeadlineCompletion(_:)` with the displayed occurrence so only that occurrence changes.

- [ ] **Step 6: Implement Needs Placement repair**

The toolbar badge shows the combined unresolved count. Matrix Items can choose a valid row and Period, after which `MatrixStore.placeItem` writes a manual-placement transition. DDL rows explain whether a matching category row or covering Period is missing and link to Matrix Edit; never permit arbitrary DDL placement.

- [ ] **Step 7: Verify all item interactions**

Test simultaneous completion timers, reversal at 9.9 seconds, expiry after 10 seconds, app close/reopen behavior, repeating DDL occurrence completion, manual migration, skip, deletion, and Needs Placement recovery.

---

