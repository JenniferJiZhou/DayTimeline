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

