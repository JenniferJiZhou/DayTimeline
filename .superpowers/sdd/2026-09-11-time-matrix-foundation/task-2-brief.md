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

