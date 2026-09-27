# Time Matrix Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a first usable Time Matrix inside Tasks with configurable rows and periods, flexible Matrix Items, live DDL projection, migration, ten-second completion reversal, CloudKit sync, and a responsive two-axis grid.

**Architecture:** Keep Matrix persistence in the existing synchronized SwiftData configuration and construct a dedicated `MatrixStore` beside `CalendarStore`. Put period, placement, rollover, conflict, and presentation decisions in Foundation-only policies; keep SwiftUI views declarative and use one two-axis scroll surface so headers cannot drift from cells.

**Tech Stack:** Swift 5, SwiftUI, SwiftData, CloudKit, Combine, Foundation, standalone Swift policy tests, Xcode 26 toolchain.

**Spec:** `docs/superpowers/specs/2026-09-11-time-matrix-foundation-design.md`

## Global Constraints

- Preserve macOS 14.0 and iOS 17.0 deployment targets.
- `Matrix Item` is an internal name; cards and creation UI show only the content and natural actions.
- The first release exposes one Matrix but every persisted Matrix entity carries a stable Matrix ID.
- Do not add Session linking, Course Plan import, AI import, multiple-Matrix management, an unscheduled drawer, priority, complex item types, or a completed-items setting.
- One Life Category may bind to only one row in a Matrix.
- Matrix Items can migrate and become Catch Up; they never use Overdue wording.
- DDL remains the only source of truth for Hard Deadline content and never migrates.
- Completed and skipped content remains stored but is hidden from the Matrix main view.
- Completion stays gray and struck through in place for exactly 10 seconds; clicking the same checkbox during that interval reopens it; do not show a separate Undo banner.
- Add Matrix models to the existing `DayTimelineSynced` configuration; do not create another store, database name, or `ModelContainer`.
- Keep Tasks' existing DO UI behavior unchanged.
- The directory is not a Git repository; do not initialize Git and omit commit steps.

---

## File Structure

Create focused files rather than expanding `TasksView.swift` or `PersistentModels.swift` further:

- `Shared/Models/MatrixDomain.swift`: value types, raw-value enums, drafts, snapshots, and edit-impact types.
- `Shared/Utils/MatrixPeriodPolicy.swift`: period generation, normalization, validation, and current-period lookup.
- `Shared/Utils/MatrixPlacementPolicy.swift`: date routing, maximum-overlap remapping, row uniqueness, and Needs Placement reasons.
- `Shared/Utils/MatrixRolloverPolicy.swift`: deterministic automatic Catch Up commands and idempotency keys.
- `Shared/Utils/MatrixPresentationPolicy.swift`: cell ordering, four-item truncation, terminal visibility, and completion-delay constant.
- `Shared/Persistence/MatrixPersistentModels.swift`: the five synchronized SwiftData model classes.
- `Shared/Stores/MatrixStore.swift`: Matrix CRUD, item actions, transitions, refresh, reconciliation, and edit application.
- `Views/MatrixView.swift`: top-level Matrix states and sheet routing.
- `Views/MatrixSetupView.swift`: first-run setup and full Matrix edit sheet.
- `Views/MatrixGridView.swift`: the single two-axis scroll surface, pinned overlays, rows, cells, and cards.
- `Views/MatrixItemDetailView.swift`: Matrix Item create/edit/detail sheet.
- `Views/MatrixNeedsPlacementView.swift`: unresolved-item list and repair actions.
- `Tests/MatrixPeriodPolicyTests.swift`, `Tests/MatrixPlacementPolicyTests.swift`, `Tests/MatrixRolloverPolicyTests.swift`, `Tests/MatrixPresentationPolicyTests.swift`, `Tests/MatrixPersistenceTests.swift`, `Tests/MatrixStoreTests.swift`: deterministic executable tests.
- `Tests/TasksMatrixSurfaceSourceTests.swift`, `Tests/MatrixSetupSourceTests.swift`, `Tests/MatrixGridSourceTests.swift`, `Tests/MatrixInteractionSourceTests.swift`: focused source-contract regression tests for SwiftUI structure that is otherwise difficult to exercise without a UI-test target.

Modify existing files only at integration boundaries:

- `DayTimelineApp.swift`: schema membership, store construction, detached-store recovery, and recovery report.
- `Views/RootView.swift`: inject and refresh `MatrixStore` with the existing calendar store.
- `Views/TasksView.swift`: add the `DO / Matrix` surface switch while preserving current DO content.
- `Shared/Stores/CalendarStore.swift`: include Matrix records in development reset only.
- `DayTimeline.xcodeproj/project.pbxproj`: add new production Swift files to the main target.

---

### Task 1: Define the Matrix domain and period rules

**Files:**
- Create: `Shared/Models/MatrixDomain.swift`
- Create: `Shared/Utils/MatrixPeriodPolicy.swift`
- Create: `Tests/MatrixPeriodPolicyTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces: `MatrixItemStatus`, `MatrixItemSource`, `MatrixTransitionReason`, `MatrixNeedsPlacementReason`, `MatrixPeriodGenerationMode`, `MatrixPeriodSnapshot`, `MatrixRowSnapshot`, `MatrixItemSnapshot`, `MatrixConfigurationDraft`, `MatrixConfigurationError`, and `MatrixPeriodPolicy`.
- `MatrixPeriodPolicy.generate(start:endExclusive:mode:calendar:) throws -> [MatrixPeriodSnapshot]`
- `MatrixPeriodPolicy.validate(_:) throws`
- `MatrixPeriodPolicy.period(containing:in:) -> MatrixPeriodSnapshot?`
- Uses half-open date ranges `[startDate, endDateExclusive)` everywhere.

- [ ] **Step 1: Write the failing period-policy executable test**

Create `Tests/MatrixPeriodPolicyTests.swift` with fixed UTC dates and assertions for weekly generation, N-day generation, custom gaps, overlap rejection, and boundary membership:

```swift
import Foundation

@main
enum MatrixPeriodPolicyTests {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = date(2026, 8, 10, calendar)
        let end = date(2026, 8, 31, calendar)

        let weeks = try MatrixPeriodPolicy.generate(
            start: start,
            endExclusive: end,
            mode: .weekly,
            calendar: calendar
        )
        assert(weeks.count == 3)
        assert(weeks[0].startDate == start)
        assert(weeks[0].endDateExclusive == date(2026, 8, 17, calendar))
        assert(weeks[2].endDateExclusive == end)

        let fiveDay = try MatrixPeriodPolicy.generate(
            start: start,
            endExclusive: date(2026, 8, 22, calendar),
            mode: .fixedDays(5),
            calendar: calendar
        )
        assert(fiveDay.map { calendar.dateComponents([.day], from: $0.startDate, to: $0.endDateExclusive).day! } == [5, 5, 2])

        let custom = [
            MatrixPeriodSnapshot(id: UUID(), title: "A", startDate: start, endDateExclusive: date(2026, 8, 15, calendar), sortOrder: 0),
            MatrixPeriodSnapshot(id: UUID(), title: "B", startDate: date(2026, 8, 20, calendar), endDateExclusive: end, sortOrder: 1),
        ]
        try MatrixPeriodPolicy.validate(custom)
        assert(MatrixPeriodPolicy.period(containing: date(2026, 8, 16, calendar), in: custom) == nil)
        assert(MatrixPeriodPolicy.period(containing: date(2026, 8, 20, calendar), in: custom)?.title == "B")

        let overlapping = custom + [
            MatrixPeriodSnapshot(id: UUID(), title: "C", startDate: date(2026, 8, 14, calendar), endDateExclusive: date(2026, 8, 21, calendar), sortOrder: 2),
        ]
        do {
            try MatrixPeriodPolicy.validate(overlapping)
            assertionFailure("Overlapping periods must fail validation")
        } catch MatrixConfigurationError.overlappingPeriods {
        }
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
}
```

- [ ] **Step 2: Run the test to verify RED**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc \
  Tests/MatrixPeriodPolicyTests.swift \
  -o /tmp/MatrixPeriodPolicyTests
```

Expected: compilation fails because the Matrix domain and policy types do not exist.

- [ ] **Step 3: Implement exact domain enums and period behavior**

In `MatrixDomain.swift`, define raw-value enums with stable stored values and snapshots that are `Identifiable`, `Hashable`, and `Sendable`:

```swift
enum MatrixItemStatus: String, Codable, CaseIterable, Sendable {
    case planned
    case catchUp
    case completed
    case skipped
    case needsPlacement
}

enum MatrixItemSource: String, Codable, Sendable {
    case manual
    case session
}

enum MatrixTransitionReason: String, Codable, Sendable {
    case created
    case automaticCatchUp
    case manualMigration
    case structuralRemap
    case completed
    case reopened
    case skipped
    case manuallyPlaced
}

enum MatrixNeedsPlacementReason: String, Codable, Sendable {
    case missingRow
    case missingPeriod
    case noCurrentPeriod
    case noOverlappingPeriod
}

enum MatrixPeriodGenerationMode: Hashable, Sendable {
    case weekly
    case fixedDays(Int)
    case custom
}
```

Define `MatrixPeriodSnapshot` with `id`, `title`, `startDate`, `endDateExclusive`, and `sortOrder`; define the remaining draft and snapshot types listed in Interfaces without SwiftUI dependencies. `MatrixConfigurationDraft` must carry a stable matrix ID during edit, but use a new ID during first setup.

In `MatrixPeriodPolicy.swift`, normalize input dates to calendar day boundaries, reject `endExclusive <= start`, reject `fixedDays < 1`, permit gaps, and reject any pair whose half-open intervals intersect. Weekly and fixed-day generation must truncate the last period at the requested Matrix end date.

- [ ] **Step 4: Run the policy test to verify GREEN**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc \
  Shared/Models/MatrixDomain.swift \
  Shared/Utils/MatrixPeriodPolicy.swift \
  Tests/MatrixPeriodPolicyTests.swift \
  -o /tmp/MatrixPeriodPolicyTests && /tmp/MatrixPeriodPolicyTests
```

Expected: exit code 0 and no assertion output.

- [ ] **Step 5: Add production files to the main target and build**

Add `MatrixDomain.swift` to the Models group and `MatrixPeriodPolicy.swift` to the Utils group in `project.pbxproj`; add both to the DayTimeline Sources phase. Run a macOS build and require `BUILD SUCCEEDED`.

---

### Task 2: Implement placement, rollover, and presentation policies

**Files:**
- Create: `Shared/Utils/MatrixPlacementPolicy.swift`
- Create: `Shared/Utils/MatrixRolloverPolicy.swift`
- Create: `Shared/Utils/MatrixPresentationPolicy.swift`
- Create: `Tests/MatrixPlacementPolicyTests.swift`
- Create: `Tests/MatrixRolloverPolicyTests.swift`
- Create: `Tests/MatrixPresentationPolicyTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: Task 1 snapshots and enums.
- Produces: `MatrixPlacementPolicy.destinationPeriod(previousPeriodID:previousRange:candidates:)`, `periodID(for:periods:)`, `validateUniqueRows(_:)`, and `MatrixPlacementDecision`.
- Produces: `MatrixRolloverPolicy.commands(items:periods:existingIdempotencyKeys:now:) -> [MatrixRolloverCommand]`.
- Produces: `MatrixPresentationPolicy.completedHideDelay`, `visibleItems`, `orderedCards`, and `collapsedCards`.

- [ ] **Step 1: Write maximum-overlap and category-routing tests**

In `MatrixPlacementPolicyTests.swift`, assert all approved branches with literal ranges:

```swift
let old = DateInterval(start: day(1), end: day(8))
let sameID = UUID()
let same = MatrixPeriodSnapshot(id: sameID, title: "Edited W1", startDate: day(7), endDateExclusive: day(14), sortOrder: 0)
let wider = MatrixPeriodSnapshot(id: UUID(), title: "Other", startDate: day(1), endDateExclusive: day(7), sortOrder: 1)
assert(MatrixPlacementPolicy.destinationPeriod(previousPeriodID: sameID, previousRange: old, candidates: [same, wider])?.id == sameID)

let early = MatrixPeriodSnapshot(id: UUID(), title: "Early", startDate: day(1), endDateExclusive: day(5), sortOrder: 0)
let late = MatrixPeriodSnapshot(id: UUID(), title: "Late", startDate: day(4), endDateExclusive: day(8), sortOrder: 1)
assert(MatrixPlacementPolicy.destinationPeriod(previousPeriodID: UUID(), previousRange: old, candidates: [late, early])?.id == early.id)
assert(MatrixPlacementPolicy.destinationPeriod(previousPeriodID: UUID(), previousRange: DateInterval(start: day(20), end: day(22)), candidates: [early, late]) == nil)
```

Also assert duplicate Life Category IDs throw `MatrixConfigurationError.duplicateCategoryBinding` and a DDL exactly at `endDateExclusive` routes to the next Period, not the previous one.

- [ ] **Step 2: Write rollover and presentation tests**

In `MatrixRolloverPolicyTests.swift`, use one Planned item in an expired Period, one Catch Up item in an expired Period, one completed item, one future item, and an existing idempotency key. Assert:

- Planned moves to current Period and becomes Catch Up.
- Catch Up moves again and stays Catch Up.
- completed/future items do not move.
- an existing key suppresses a duplicate command.
- a gap containing `now` produces `.needsPlacement(.noCurrentPeriod)`.

In `MatrixPresentationPolicyTests.swift`, assert:

```swift
assert(MatrixPresentationPolicy.completedHideDelay == 10)
assert(MatrixPresentationPolicy.isNormallyVisible(status: .planned))
assert(!MatrixPresentationPolicy.isNormallyVisible(status: .completed))
assert(!MatrixPresentationPolicy.isNormallyVisible(status: .skipped))
let collapsed = MatrixPresentationPolicy.collapsedCards(deadlines: twoDeadlines, catchUp: twoCatchUp, planned: twoPlanned, limit: 4)
assert(collapsed.visible.map(\.kind) == [.deadline, .deadline, .catchUp, .catchUp])
assert(collapsed.hiddenCount == 2)
```

- [ ] **Step 3: Run all three tests to verify RED**

Run these commands without the missing production policy files:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Tests/MatrixPlacementPolicyTests.swift -o /tmp/MatrixPlacementPolicyTests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Tests/MatrixRolloverPolicyTests.swift -o /tmp/MatrixRolloverPolicyTests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Tests/MatrixPresentationPolicyTests.swift -o /tmp/MatrixPresentationPolicyTests
```

Expected: compilation fails on missing placement, rollover, and presentation policies.

- [ ] **Step 4: Implement the pure policies**

Use interval duration for overlap, then stable deterministic tie-breaking:

```swift
static func destinationPeriod(
    previousPeriodID: UUID?,
    previousRange: DateInterval,
    candidates: [MatrixPeriodSnapshot]
) -> MatrixPeriodSnapshot? {
    if let previousPeriodID,
       let same = candidates.first(where: { $0.id == previousPeriodID }),
       overlapDays(previousRange, same.dateInterval) > 0 {
        return same
    }

    return candidates
        .map { ($0, overlapDays(previousRange, $0.dateInterval)) }
        .filter { $0.1 > 0 }
        .sorted {
            if $0.1 == $1.1 { return $0.0.startDate < $1.0.startDate }
            return $0.1 > $1.1
        }
        .first?.0
}
```

Generate rollover idempotency keys as a stable string containing item ID, source Period ID, target Period ID, and target Period start timestamp. Do not use titles or localized dates.

Set `MatrixPresentationPolicy.completedHideDelay` to `10`. Return card descriptors ordered by kind first and stable `sortOrder`/date second; never sort inside SwiftUI `body`.

- [ ] **Step 5: Run all three policy tests to verify GREEN**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Tests/MatrixPlacementPolicyTests.swift -o /tmp/MatrixPlacementPolicyTests && /tmp/MatrixPlacementPolicyTests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Tests/MatrixRolloverPolicyTests.swift -o /tmp/MatrixRolloverPolicyTests && /tmp/MatrixRolloverPolicyTests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPresentationPolicy.swift Tests/MatrixPresentationPolicyTests.swift -o /tmp/MatrixPresentationPolicyTests && /tmp/MatrixPresentationPolicyTests
```

Expected: all exit 0.

- [ ] **Step 6: Register files and build the main app**

Add the three policy files to the Utils group and main Sources phase. Run the macOS build; require `BUILD SUCCEEDED`.

---

### Task 3: Add synchronized Matrix persistence without creating another store

**Files:**
- Create: `Shared/Persistence/MatrixPersistentModels.swift`
- Modify: `DayTimelineApp.swift:183-241`
- Modify: `DayTimelineApp.swift:493-820`
- Modify: `DayTimelineApp.swift:1956-1978`
- Modify: `Shared/Stores/CalendarStore.swift:1017-1032`
- Create: `Tests/MatrixPersistenceTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces: `PersistedMatrix`, `PersistedMatrixPeriod`, `PersistedMatrixRow`, `PersistedMatrixItem`, and `PersistedMatrixTransition`.
- All persisted references are stable UUID scalar fields, not SwiftData relationships.
- All non-optional properties have defaults compatible with CloudKit-backed SwiftData.
- `PersistedMatrixTransition.idempotencyKey` is globally unique by policy even though SwiftData does not enforce a unique attribute in CloudKit.

- [ ] **Step 1: Write the in-memory persistence test**

Create an `@MainActor @main` executable that constructs an in-memory schema containing the five new models, inserts one linked graph by UUID, saves, creates a fresh `ModelContext`, and verifies every ID and raw value. Transition idempotency is tested after `MatrixStore` exists in Task 4.

- [ ] **Step 2: Run the test to verify RED**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Tests/MatrixPersistenceTests.swift -o /tmp/MatrixPersistenceTests
```

Expected: failure because the persisted Matrix types do not exist.

- [ ] **Step 3: Implement the five persisted models**

Use the following stored shapes:

```swift
@Model final class PersistedMatrix {
    var id: UUID = UUID()
    var name: String = ""
    var startDate: Date = .now
    var endDateExclusive: Date = .now
    var createdAt: Date = .now
    var updatedAt: Date = .now
}

@Model final class PersistedMatrixPeriod {
    var id: UUID = UUID()
    var matrixId: UUID = UUID()
    var title: String = ""
    var startDate: Date = .now
    var endDateExclusive: Date = .now
    var sortOrder: Int = 0
    var createdAt: Date = .now
    var updatedAt: Date = .now
}

@Model final class PersistedMatrixRow {
    var id: UUID = UUID()
    var matrixId: UUID = UUID()
    var name: String = ""
    var lifeCategoryId: UUID = UUID()
    var sortOrder: Int = 0
    var createdAt: Date = .now
    var updatedAt: Date = .now
}

@Model final class PersistedMatrixItem {
    var id: UUID = UUID()
    var matrixId: UUID = UUID()
    var rowId: UUID?
    var lifeCategoryId: UUID = UUID()
    var currentPeriodId: UUID?
    var originalPeriodId: UUID?
    var placementStartDate: Date?
    var placementEndDateExclusive: Date?
    var title: String = ""
    var note: String = ""
    var statusRawValue: String = MatrixItemStatus.planned.rawValue
    var sourceRawValue: String = MatrixItemSource.manual.rawValue
    var needsPlacementReasonRawValue: String?
    var completedAt: Date?
    var sortOrder: Double = 0
    var createdAt: Date = .now
    var updatedAt: Date = .now
}

@Model final class PersistedMatrixTransition {
    var id: UUID = UUID()
    var matrixId: UUID = UUID()
    var itemId: UUID = UUID()
    var fromPeriodId: UUID?
    var toPeriodId: UUID?
    var reasonRawValue: String = MatrixTransitionReason.created.rawValue
    var resultingStatusRawValue: String = MatrixItemStatus.planned.rawValue
    var idempotencyKey: String = ""
    var occurredAt: Date = .now
}
```

Provide complete initializers and computed enum accessors. Do not add `@Attribute(.unique)` because CloudKit-backed SwiftData does not support that constraint reliably; dedupe transitions in `MatrixStore` using fetched keys.

- [ ] **Step 4: Add all five models to the existing synchronized and combined schemas**

Append them to `synchronizedSchema` and `combinedSchema`. Do not add them to `localSchema`. Keep `legacySchema` unchanged because it describes the pre-split store.

- [ ] **Step 5: Extend detached-store recovery and development reset**

In `mergeMissingSyncedRecords`, fetch each new model by stable ID, insert missing records, and verify the inserted ID sets after save. Add five counters to `SyncedStoreMergeReport.totalInserted`. In `resetLocalDataForDevelopment`, delete transitions, items, rows, periods, then matrices before deleting categories.

- [ ] **Step 6: Run persistence and schema verification**

Run the in-memory test:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Persistence/MatrixPersistentModels.swift Tests/MatrixPersistenceTests.swift -o /tmp/MatrixPersistenceTests && /tmp/MatrixPersistenceTests
```

Then run a macOS build. The complete store-split self-test runs after the final fresh build in Task 9, when recovery logic and all Matrix files are present.

---

### Task 4: Build `MatrixStore` and transactional configuration editing

**Files:**
- Create: `Shared/Stores/MatrixStore.swift`
- Create: `Tests/MatrixStoreTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: persisted models and pure policies from Tasks 1-3.
- Produces an `@MainActor final class MatrixStore: ObservableObject` with published immutable snapshots.
- Exact entry points:

```swift
func refresh(now: Date = .now)
func createMatrix(from draft: MatrixConfigurationDraft, now: Date = .now) throws
func previewConfigurationChange(_ draft: MatrixConfigurationDraft) throws -> MatrixEditImpact
func applyConfigurationChange(_ draft: MatrixConfigurationDraft, now: Date = .now) throws
func createItem(title: String, note: String, rowID: UUID, periodID: UUID, now: Date = .now) throws
func updateItem(id: UUID, title: String, note: String, now: Date = .now) throws
func migrateItem(id: UUID, to periodID: UUID, now: Date = .now) throws
func skipItem(id: UUID, now: Date = .now) throws
func setItemCompleted(id: UUID, isCompleted: Bool, now: Date = .now) throws
func placeItem(id: UUID, rowID: UUID, periodID: UUID, now: Date = .now) throws
func deleteItem(id: UUID) throws
func deleteMatrix(id: UUID) throws
```

- [ ] **Step 1: Write store tests against an in-memory ModelContainer**

Cover these exact scenarios in `MatrixStoreTests.swift`:

- Initial creation inserts one Matrix, generated Periods, and rows in one save.
- Duplicate category rows fail without partial inserts.
- Empty item titles fail without inserting a record.
- Item creation inherits row category and Period placement range.
- Manual migration resets Catch Up to Planned and appends one transition.
- Repeating the same rollover refresh does not append another transition.
- Completion sets `completedAt`; reopening clears it.
- Skipping persists terminal state.
- Deleting one item removes only that item and its transitions.
- Deleting the Matrix removes its Matrix Items, transitions, rows, and Periods but preserves categories and all DDL.
- Deleting a row puts its items in Needs Placement and does not touch DDL storage.
- Configuration preview reports moved/unplaced counts without writing.
- Configuration apply performs all writes in one save or leaves the prior state unchanged.

- [ ] **Step 2: Run the store test to verify RED**

Run the Task 1-3 source list without `MatrixStore.swift`:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTests
```

Expected: missing `MatrixStore` errors.

- [ ] **Step 3: Implement fetch, snapshot, validation, and one-save mutations**

`MatrixStore` owns the existing `ModelContext`; it never creates a container. Fetch by active Matrix ID and publish sorted snapshot arrays. Every public mutation validates first, mutates the context, saves once, then calls `refresh(now:)`.

Use a typed error:

```swift
enum MatrixStoreError: LocalizedError {
    case emptyTitle
    case matrixMissing
    case rowMissing
    case periodMissing
    case categoryMismatch
    case invalidConfiguration(MatrixConfigurationError)
    case saveFailed(String)
}
```

On save failure, call `modelContext.rollback()` before reloading snapshots. Do not leave a partially edited structure visible.

- [ ] **Step 4: Implement transitions and reconciliation**

For every state/placement change, append one `PersistedMatrixTransition`. Before an automatic rollover insert, fetch existing keys and skip matching commands. During `refresh`, run rollover commands after fetching configuration, save only when commands are nonempty, then publish cell indexes.

Use `updatedAt` and the latest transition's `occurredAt` to repair a stale materialized status after CloudKit import. A completed or skipped latest transition remains terminal; only a later explicit `reopened` transition restores Planned.

- [ ] **Step 5: Implement structure preview and apply**

`previewConfigurationChange` calls pure validation and placement policy only. `applyConfigurationChange` updates/creates/deletes periods and rows, remaps affected Matrix Items, records structural transitions, and saves once. DDL is not mutated.

- [ ] **Step 6: Run the store tests and macOS build**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Shared/Utils/MatrixPresentationPolicy.swift Shared/Persistence/MatrixPersistentModels.swift Shared/Stores/MatrixStore.swift Tests/MatrixStoreTests.swift -o /tmp/MatrixStoreTests && /tmp/MatrixStoreTests
```

Expected: all store assertions exit 0. Then run the macOS build and require `BUILD SUCCEEDED`.

---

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

- [x] **Step 1: Add refresh and conflict regression tests**

Create two in-memory contexts representing incoming refreshes. Assert:

- the latest transition repairs stale materialized status;
- a repeated imported transition key does not duplicate history;
- completed stays terminal against an older Planned snapshot;
- a later explicit Reopened transition restores Planned;
- Rollover after a long inactive interval moves each item once to the Period containing the supplied `now`;
- Cloud refresh does not clear published cached snapshots before replacement data is ready.

- [x] **Step 2: Implement nonblocking refresh**

Fetch and reconcile into local variables, then publish one snapshot on the main actor. Preserve the last good snapshot when fetch/save fails and publish a concise `lastErrorMessage`. Do not replace the Matrix with a spinner after first load.

- [x] **Step 3: Run every standalone Matrix test**

Run the six domain/persistence/store executables and four source-contract executables. Expected: all exit code 0.

- [x] **Step 4: Run existing regression tests affected by Tasks, DDL, categories, and persistence**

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

- [x] **Step 5: Build macOS and iOS with fresh derived data**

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

- [x] **Step 7: Re-read the spec and record final evidence**

Compare every spec section to a completed task, record exact test/build commands and outputs in the execution summary, and leave Session linking, AI, multi-Matrix UI, unscheduled content, and completed-item settings untouched.
