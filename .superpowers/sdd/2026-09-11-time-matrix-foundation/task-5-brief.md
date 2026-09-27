### Task 5: Inject `MatrixStore` and add the Tasks surface switch

**Files:**
- Modify: `DayTimelineApp.swift:41-87`
- Modify: `Views/RootView.swift:12-15,79-81,201-241,249-265`
- Modify: `Views/TasksView.swift:1-47`
- Create: `Views/MatrixView.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `MatrixStore` from Task 4 and the existing `CalendarStore`.
- Produces: `TasksSurfaceMode` persisted under `dayTimeline.tasks.surfaceMode` using `@AppStorage`.
- Produces: `MatrixView(calendarStore:matrixStore:)` with empty/setup and configured states.

- [ ] **Step 1: Add a source-level acceptance test for the navigation contract**

Create `Tests/TasksMatrixSurfaceSourceTests.swift`, a short executable that reads `TasksView.swift` and requires the literals `DO`, `Matrix`, and `dayTimeline.tasks.surfaceMode`, while also requiring the old `DueBoardView`, `PersonalTaskSectionView`, and `TinyTaskStripView` references to remain.

- [ ] **Step 2: Verify RED**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/TasksMatrixSurfaceSourceTests.swift -o /tmp/TasksMatrixSurfaceSourceTests && /tmp/TasksMatrixSurfaceSourceTests
```

Expected: the executable fails because the Matrix surface mode is absent.

- [ ] **Step 3: Construct both stores from the same existing context**

In `DayTimelineApp`, add:

```swift
@StateObject private var matrixStore: MatrixStore
```

Initialize it with `container.mainContext` beside `CalendarStore`, then pass both to `RootView`. Update `RootView` to pass both into `TasksView`.

On app appearance, active scene transition, successful CloudKit import, and command URL completion, call `matrixStore.refresh()` beside the existing calendar refresh. Do not create an extra notification observer inside each Matrix cell.

- [ ] **Step 4: Preserve DO as a dedicated subview and add the segmented switch**

Extract current `TasksView.body` content unchanged into `DoTasksView`. The new wrapper owns:

```swift
@AppStorage("dayTimeline.tasks.surfaceMode")
private var surfaceModeRawValue = TasksSurfaceMode.doList.rawValue
```

Render one compact segmented Picker above the content and switch between `DoTasksView(store:)` and `MatrixView(calendarStore:matrixStore:)`. Do not instantiate both full surfaces in a `ZStack` because hidden Matrix content would continue rendering.

- [ ] **Step 5: Add the top-level Matrix states**

`MatrixView` shows:

- a lightweight local-loading state only before the first store fetch;
- `MatrixSetupView` when no Matrix exists;
- the Matrix toolbar and grid when configured;
- a nonblocking sync/error label without replacing cached content.

- [ ] **Step 6: Verify navigation and both platform builds**

Run the source acceptance test, then build macOS and iOS Simulator. Manually confirm DO is unchanged and the last selected surface restores after relaunch.

---

