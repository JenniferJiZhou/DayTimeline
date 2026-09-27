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

