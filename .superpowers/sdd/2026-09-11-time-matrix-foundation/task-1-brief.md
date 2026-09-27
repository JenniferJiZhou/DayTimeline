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

