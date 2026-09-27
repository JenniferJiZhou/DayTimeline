# Task 1 Report — Matrix domain and period rules

## Status

Completed. Commits: N/A (this checkout has no Git metadata; no repository was initialized).

## Implementation

- Added Foundation-only Matrix domain value types and the required stable raw-value enums in `Shared/Models/MatrixDomain.swift`.
- Added `MatrixPeriodPolicy` generation, half-open containment lookup, and validation in `Shared/Utils/MatrixPeriodPolicy.swift`.
  - Generation normalizes both bounds to the supplied calendar's day boundary.
  - Weekly and fixed-day periods truncate their final interval at the requested exclusive end.
  - Validation permits gaps, rejects invalid/empty ranges, and rejects half-open interval intersections.
  - Custom mode returns no generated periods; callers supply and validate explicit periods.
- Added both production files to their respective `Models`/`Utils` groups and to the `DayTimeline` main target Sources build phase.

## TDD evidence

### RED

Test written first: `Tests/MatrixPeriodPolicyTests.swift`.

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Tests/MatrixPeriodPolicyTests.swift -o /tmp/MatrixPeriodPolicyTests
```

The first sandboxed invocation could not create Xcode's module cache. Re-running the same command where that cache was accessible exited `1` and reported the expected missing Matrix symbols, including `cannot find 'MatrixPeriodPolicy' in scope`, `cannot find 'MatrixPeriodSnapshot' in scope`, and `cannot find 'MatrixConfigurationError' in scope`. The standalone compiler additionally reported its existing `@main` single-source diagnostic; the missing Matrix types remained the feature-under-test failure.

### GREEN

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Tests/MatrixPeriodPolicyTests.swift -o /tmp/MatrixPeriodPolicyTests && /tmp/MatrixPeriodPolicyTests
```

Exit `0`; no assertion output. The exact focused command was rerun during final verification with the same result.

## Build verification

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -destination 'generic/platform=macOS' build
```

Exit `0` with `** BUILD SUCCEEDED **`.

The build logged two pre-existing project/platform notices only: AppIntents metadata extraction was skipped because the target has no `AppIntents.framework` dependency, and the macOS plist tool removed unsupported `remote-notification` from `UIBackgroundModes`. There were no Matrix-related warnings or errors.

## Changed files

- `Shared/Models/MatrixDomain.swift` (created)
- `Shared/Utils/MatrixPeriodPolicy.swift` (created)
- `Tests/MatrixPeriodPolicyTests.swift` (created)
- `DayTimeline.xcodeproj/project.pbxproj` (modified)
- `.superpowers/sdd/2026-09-11-time-matrix-foundation/task-1-report.md` (created; required report)

## Self-check and risks

- Confirmed all required public interface names are present and all declared snapshots are `Identifiable`, `Hashable`, and `Sendable`.
- Confirmed `MatrixDomain.swift` is in Models, `MatrixPeriodPolicy.swift` is in Utils, and both have a `DayTimeline` Sources entry.
- The range contract is consistently half-open: a date equal to `endDateExclusive` does not match the preceding period.
- `MatrixConfigurationDraft` owns a `matrixID` with a default new UUID for first setup; edit callers must pass their existing Matrix ID to retain identity.
- No Task 2 policy or UI work was started.

## Fix Round 1 — half-open boundary regression

- Removed `MatrixPeriodSnapshot.dateInterval`. Foundation `DateInterval` treats its end as contained and lets adjacent ranges intersect, so exposing it could violate the Matrix half-open range contract.
- Extended `Tests/MatrixPeriodPolicyTests.swift` with fixed-UTC assertions that a date exactly at a Period's `endDateExclusive` is not in that Period, while the shared boundary is included by the following adjacent Period.

Focused regression command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc Shared/Models/MatrixDomain.swift Shared/Utils/MatrixPeriodPolicy.swift Tests/MatrixPeriodPolicyTests.swift -o /tmp/MatrixPeriodPolicyTests && /tmp/MatrixPeriodPolicyTests
```

Result: exit `0`, with no compiler, runtime, or assertion output. A macOS build was not rerun for this round because the focused compile includes every changed Swift source and the removed member had no main-target call sites; the previous main-target build remains `BUILD SUCCEEDED`.
