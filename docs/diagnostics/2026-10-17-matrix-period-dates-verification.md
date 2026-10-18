# Matrix period date display verification — 2026-10-17

## Scope

- Per-Matrix `Show date ranges` option in Edit → Time Periods, default off.
- Smaller secondary parenthesized inclusive calendar dates above the unchanged title.
- Shared header height is 52 points off / 68 points on; task placement semantics unchanged.
- Defaulted persisted Boolean is copied through creation, editing, reload, and recovery. No store URLs or schema migration architecture changed.

## Evidence

- Behavioral RED: native creation test failed before the store mapped the new flag (`preference-red.log`, expected exit 133). Pure header policy initially failed 8 date annotation checks.
- GREEN: native app-module test `Tests/Native/MatrixPeriodDatePreferenceTests.swift` passed creation, edit, fresh-context reload, private file-store reopening, and unchanged items/periods/rows/history assertions.
- `Tests/MatrixPeriodHeaderPolicyTests.swift`: 11 checks passed, including default off, exact title preservation, inclusive end, single day, month/year boundaries, leap day, and daylight-saving transitions.
- Mac Debug build: succeeded.
- iOS Simulator build with signing disabled: succeeded. No real-device UI check.
- Full `Scripts/run-tests.sh`: 49 passed, 6 compile failures. CalendarStoreObservationTests, CalendarStoreSessionQueryTests, MatrixPersistenceTests, MatrixStoreTests, PlanActualAssociationTests, and PlanArchiveTests were blocked by `sandbox_apply: Operation not permitted` / SwiftData macro-plugin malformed response. This is not an all-green suite.
- Independent scoped read-only review found no actionable defect.
- Native UI check used a separate `MatrixCheck.app` with an in-memory container, not the production app or records. Verified default off, enable/save, dates above titles, fresh Edit retaining the checked option, Cancel discarding an uncommitted toggle, and disable/save restoring title-only display while retaining the task. Fixture typography used fallback fonts; production bundled-font rendering was not separately checked.

Logs and disposable fixture artifacts: `/tmp/daytimeline-matrix-dates-77TZUK/`.

## Not claimed

- Actual pre-change production-store migration or live CloudKit cross-device sync.
- Production app deployment/restart or real iPhone interaction.
- Fixes to any pre-existing Matrix layout outside the date-annotation change.
