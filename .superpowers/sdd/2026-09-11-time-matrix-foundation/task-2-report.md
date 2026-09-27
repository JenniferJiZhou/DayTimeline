# Task 2 Report — Matrix placement, rollover, and presentation policies

## Status

Completed. Commits: N/A (this checkout has no Git metadata; no repository was initialized).

## Implementation

- Added `MatrixPlacementPolicy` with strict positive-duration overlap calculated from explicit `startDate` and `endDateExclusive` bounds. It prioritizes an overlapping previous Period ID, then maximum overlap, earliest start date, and UUID for deterministic ties. It also routes DDL dates through half-open containment, validates unique Life Category row bindings, and exposes `MatrixPlacementDecision`.
- Added `MatrixRolloverPolicy` and `MatrixRolloverCommand`. Expired Planned and Catch Up items move to the Period containing `now` as Catch Up; terminal and future items do not move. Missing source/current Periods produce typed Needs Placement commands. Rollover keys contain only the item UUID, source Period UUID, target Period UUID, and a POSIX-formatted target-start Unix timestamp.
- Added `MatrixPresentationPolicy` plus Foundation-only card descriptors. It filters terminal items, orders deadline/Catch Up/Planned cards deterministically before truncation, exposes the 10-second completion delay, and reports hidden-card count.
- Registered all three new policy sources in the existing Utils group and DayTimeline Sources phase without removing the Task 1 entries.

## TDD evidence

### RED

All three executable tests were written before their policy source files existed, then the required compiles were run. The first sandboxed attempt could not access Xcode's shared module cache; rerunning the same commands with that cache available produced the intended missing-policy failures.

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Tests/MatrixPlacementPolicyTests.swift -o /tmp/MatrixPlacementPolicyTests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Tests/MatrixRolloverPolicyTests.swift -o /tmp/MatrixRolloverPolicyTests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Tests/MatrixPresentationPolicyTests.swift -o /tmp/MatrixPresentationPolicyTests
```

Each exited nonzero for the expected missing feature: `MatrixPlacementPolicy`, `MatrixRolloverPolicy`, and `MatrixPresentationPolicy`/presentation descriptors respectively.

### GREEN

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixPlacementPolicy.swift Tests/MatrixPlacementPolicyTests.swift -o /tmp/MatrixPlacementPolicyTests && /tmp/MatrixPlacementPolicyTests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Shared/Utils/MatrixRolloverPolicy.swift Tests/MatrixRolloverPolicyTests.swift -o /tmp/MatrixRolloverPolicyTests && /tmp/MatrixRolloverPolicyTests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPresentationPolicy.swift Tests/MatrixPresentationPolicyTests.swift -o /tmp/MatrixPresentationPolicyTests && /tmp/MatrixPresentationPolicyTests
```

All three exited `0` with no compiler, runtime, or assertion output. The final placement run includes the adjacent-boundary regression: a candidate beginning exactly at the old range's exclusive end has zero overlap and is not selected.

## Build verification

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=macOS' build
```

Exit `0` with `** BUILD SUCCEEDED **`. The build emitted only the existing AppIntents metadata-extraction notice and macOS removal of unsupported `remote-notification` background mode; neither is Matrix-related.

## Changed files

- `Shared/Utils/MatrixPlacementPolicy.swift` (created)
- `Shared/Utils/MatrixRolloverPolicy.swift` (created)
- `Shared/Utils/MatrixPresentationPolicy.swift` (created)
- `Tests/MatrixPlacementPolicyTests.swift` (created)
- `Tests/MatrixRolloverPolicyTests.swift` (created)
- `Tests/MatrixPresentationPolicyTests.swift` (created)
- `DayTimeline.xcodeproj/project.pbxproj` (modified)
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-2-report.md` (created; required report)

## Self-check and risks

- Confirmed no Foundation `DateInterval.contains` or `intersects` call defines Matrix range membership; placement overlap is positive only, and DDL routing delegates to the existing half-open Period policy.
- Confirmed presentation sorting completes before consumers render cards, the default compact limit is four, and terminal Matrix statuses are hidden in normal presentation.
- Confirmed rollover key content excludes titles and localized dates. It uses a fixed POSIX numeric Unix timestamp at microsecond precision, appropriate for Period boundaries that are normalized to whole days.
- The policy-only card descriptor deliberately carries just stable presentation metadata. Task 7 remains responsible for building descriptors from actual DDL and Matrix item view data.
