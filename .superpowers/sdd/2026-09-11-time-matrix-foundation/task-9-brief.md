### Task 9: Complete refresh integration, sync conflict repair, and end-to-end verification

**Files:**
- Modify: `Shared/Stores/MatrixStore.swift`
- Modify: `Views/RootView.swift`
- Modify: `DayTimelineApp.swift`
- Modify: `Tests/MatrixStoreTests.swift`
- Modify: `Tests/MatrixGridSourceTests.swift`
- Modify: `docs/superpowers/plans/2026-09-11-time-matrix-foundation.md` checkboxes during execution

**Interfaces:**
- Consumes: all prior tasks.
- Produces: a complete first-phase Matrix that refreshes on appearance, active scene, and successful CloudKit import without blocking cached UI.

- [ ] **Step 1: Add refresh and conflict regression tests**

Create two in-memory contexts representing incoming refreshes. Assert:

- the latest transition repairs stale materialized status;
- a repeated imported transition key does not duplicate history;
- completed stays terminal against an older Planned snapshot;
- a later explicit Reopened transition restores Planned;
- Rollover after a long inactive interval moves each item once to the Period containing the supplied `now`;
- Cloud refresh does not clear published cached snapshots before replacement data is ready.

- [ ] **Step 2: Implement nonblocking refresh**

Fetch and reconcile into local variables, then publish one snapshot on the main actor. Preserve the last good snapshot when fetch/save fails and publish a concise `lastErrorMessage`. Do not replace the Matrix with a spinner after first load.

- [ ] **Step 3: Run every standalone Matrix test**

Run the six domain/persistence/store executables and four source-contract executables. Expected: all exit code 0.

- [ ] **Step 4: Run existing regression tests affected by Tasks, DDL, categories, and persistence**

Run the category hierarchy regression test:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc \
  Shared/Models/LifeCategory.swift \
  Tests/LifeCategoryHierarchyPolicyTests.swift \
  -o /tmp/LifeCategoryHierarchyPolicyTests && /tmp/LifeCategoryHierarchyPolicyTests
```

Run the existing deadline-folding interaction test:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineMatrixInteractionCache \
xcrun swiftc Shared/Utils/TimelineLayout.swift \
  Tests/TimelineInteractionPolicyTests.swift \
  -o /tmp/TimelineInteractionPolicyTests && /tmp/TimelineInteractionPolicyTests
```

- [ ] **Step 5: Build macOS and iOS with fresh derived data**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet \
  -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /tmp/DayTimelineTimeMatrixMac \
  CODE_SIGNING_ALLOWED=NO build

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet \
  -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/DayTimelineTimeMatrixIOS \
  CODE_SIGNING_ALLOWED=NO build
```

Expected: both commands exit 0 with `BUILD SUCCEEDED`.

Then run the existing store-split and command-interface self-test with an isolated home:

```bash
CFFIXED_USER_HOME=/tmp/DayTimelineTimeMatrixSelfTest \
DAYTIMELINE_RUN_STORE_SPLIT_SELF_TEST=1 \
DAYTIMELINE_DISABLE_CLOUD_SYNC=1 \
/tmp/DayTimelineTimeMatrixMac/Build/Products/Debug/DayTimeline.app/Contents/MacOS/DayTimeline
```

Expected output contains `DayTimeline store split and app capture self-tests passed` and `/tmp/DayTimelineTimeMatrixSelfTest/Library/Application Support/DayTimeline/StoreSplitSelfTest/SELF_TEST_PASSED` exists.

- [ ] **Step 6: Perform the macOS acceptance walkthrough**

Use a fresh local test store with Cloud sync disabled and verify in order:

1. Tasks opens on DO and current DO content is unchanged.
2. Switching to Matrix shows first-run setup and restores Matrix after relaunch.
3. Weekly, N-day, and custom periods create correctly.
4. Duplicate row categories and overlapping Periods cannot save.
5. A full cell still exposes its hover Add button.
6. DDL appears once in the correct row/Period and opens the original detail card.
7. A Matrix Item completes in place, reverses from the same checkbox, and hides at ten seconds.
8. Manual migration resets the card to Planned; automatic rollover makes it Catch Up.
9. Editing Periods shows impact counts and applies maximum-overlap mapping.
10. Deleting a row preserves items in Needs Placement and preserves all DDL.
11. Twenty-by-twenty scrolling keeps headers aligned without full-page loading.

- [ ] **Step 7: Re-read the spec and record final evidence**

Compare every spec section to a completed task, record exact test/build commands and outputs in the execution summary, and leave Session linking, AI, multi-Matrix UI, unscheduled content, and completed-item settings untouched.
