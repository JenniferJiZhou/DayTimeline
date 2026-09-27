### Task 6: Implement first-run setup and full Matrix editing

**Files:**
- Create: `Views/MatrixSetupView.swift`
- Modify: `Views/MatrixView.swift`
- Create: `Tests/MatrixSetupSourceTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `MatrixConfigurationDraft`, `MatrixPeriodPolicy`, `MatrixStore.createMatrix`, `previewConfigurationChange`, and `applyConfigurationChange`.
- Produces: `MatrixSetupView(mode:draft:categories:onPreview:onSave:onCancel:)` for both first-run and full Edit.

- [ ] **Step 1: Write setup source and policy assertions**

Require the setup source to contain fields/actions for Matrix name, start date, exclusive end selection normalized from an inclusive UI date, Weekly, Every N Days, Custom, rows, Life Category binding, Preview, Save, and Cancel. Extend the period test to assert generated titles and partial final Period behavior.

- [ ] **Step 2: Verify RED**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/MatrixSetupSourceTests.swift -o /tmp/MatrixSetupSourceTests && /tmp/MatrixSetupSourceTests
```

Expected: source test fails because `MatrixSetupView.swift` does not exist.

- [ ] **Step 3: Build the reusable initialization/edit form**

Use one `NavigationStack` form with sections for identity, range, Period mode/preview, and rows. Use stable draft IDs so changing titles does not recreate entities. Filter archived/group-only Life Categories consistently with the existing picker and disable categories already bound to another row.

For custom Periods, provide explicit add/delete/reorder rows with title, start, and end dates. Display validation errors inline and disable Save until the draft is valid.

- [ ] **Step 4: Add edit-impact confirmation**

For edit mode, call `previewConfigurationChange` before save. If the impact is nonzero, show exact copy such as:

```text
This change moves 6 items and leaves 2 items needing placement. DDL dates will not be changed.
```

Confirm applies once; Cancel performs no writes. First-run setup does not show a migration warning because no items exist.

At the bottom of edit mode, provide a destructive `Delete Matrix` action with a second confirmation that reports the Matrix Item count and states that DDL and Life Categories will remain. Call `MatrixStore.deleteMatrix(id:)`; delete transitions, items, rows, Periods, and the Matrix in that order in one save.

- [ ] **Step 5: Wire local structural edits**

In the configured Matrix toolbar, `Edit` opens the full sheet. Double-clicking a row title opens the same sheet focused on that row; double-clicking a Period title opens it focused on that Period. Card and blank-cell double-clicks remain unassigned.

- [ ] **Step 6: Run tests and verify the setup manually**

Confirm weekly, N-day, and custom initialization; reject overlaps and duplicate categories; edit an existing structure and verify preview counts before save.

---

