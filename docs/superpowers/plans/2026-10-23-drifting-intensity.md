# Drifting Intensity Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the existing Drifting switch with an independently positioned intensity slider and make Calendar controls use existing background/counterpart colors.

**Architecture:** Extend the existing JSON annotation, shared editor, and shared checkerboard renderer. Keep intensity metadata through normalization and App Capture merges; use a Calendar-scoped control palette without recoloring other tabs or semantic content.

**Tech Stack:** Swift, SwiftUI, SwiftData, AppKit-mounted UI tests, standalone Swift tests.

**Spec:** `docs/superpowers/specs/2026-10-23-drifting-intensity-design.md`

## Global Constraints

- Slider only in Actual detail, Edit Actual, and Plan → Log Actual; no new Calendar canvas/header/toolbar control.
- Independent slider row, range 0–100; 0 disables Drifting. Whole/Part and multiple partial ranges remain.
- Upright pale checkerboard cells grow from approximately 3–17pt and remain clipped to annotated time.
- Untouched legacy annotations retain exactly 7pt cells; preview exploration does not set the app default.
- Preserve Save/Cancel, session movement, endpoint-resize draft protection, and App Capture merge annotations.
- No database reconstruction, bulk rewrite, new fixed palette colors, category-color change, Nowline change, or destructive-red change.
- Work on top of existing uncommitted changes without reverting, staging, or committing unrelated work. Do not restart or modify production data for verification.

## Review Focus

1. Old JSON missing intensity must decode, preserve its ranges, and still render 7pt after an unrelated save.
2. Capture merging two different degrees must preserve the degree at each original time; overlapping annotations use the stronger degree only in their overlap.
3. Dragging to zero and back during a partial-range draft must retain its ranges; Cancel must not persist slider edits.
4. Narrow cards must show both coverage and a usable slider without hiding Save or overlapping controls.
5. A pale counterpart must not become an unreadable prominent button on a system sheet; respect actual control surface and preserve selected-state contrast.

## Task 1: Compatible intensity persistence and renderer

**Files:** Modify `Shared/Models/ActualOffTask.swift`, `Shared/Stores/CalendarStore.swift`, `Views/SessionBlockSurface.swift`; extend `Tests/ActualOffTaskTests.swift`, `Tests/ActualOffTaskCaptureMergeTests.swift`, `Tests/Native/DriftingSurfaceTests.swift`.

**Interfaces:**
- Add `ActualOffTask.intensity: Double? = nil` and `ActualOffTaskRange.intensity: Double? = nil`, normalized to 0...1; nil means legacy/inherited, not zero.
- Add `ActualOffTask.legacyIntensity: Double = 2.0 / 7.0`, `resolvedIntensity: Double`, and `settingIntensity(_ value: Double) -> Self`; explicit slider changes clear range-specific overrides so one user action sets the entire Actual.
- Add `OffTaskBand.intensity: Double = ActualOffTask.legacyIntensity` and `cellSize: Double` with `3 + 14 * intensity`.
- Keep existing `normalized(duration:)`, `bands(...)`, and JSON interfaces. Normalization preserves intensity boundaries and coalesces adjacent equal-degree ranges; zero coverage returns nil. Invalid/nonfinite intensities fall back safely and cannot reach Canvas geometry.
- During merge, carry each source band's intensity into rebased ranges before candidates are mutated/deleted. The merged editor shows the maximum degree until the user explicitly changes its common slider.

- [x] **RED:** Extend model tests: missing-key legacy JSON → 7pt; 0/0.5/1 → off/10pt/17pt; JSON round trip retains degree; moving/clipping retains degree; overlapping 0.25 and 0.75 ranges split correctly and preserve the weaker non-overlap; NaN/nonfinite inputs cannot produce invalid geometry. Keep old range-equality assertions for legacy-only normalization.
- [x] Run `TMPDIR="$TASK_TMP" DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash Scripts/run-tests.sh`; confirm `ActualOffTaskTests` fails specifically on the absent intensity interface before implementation. The runner resolves transitive model dependencies; do not use an incomplete hand-picked source list.
- [x] Implement the model interfaces and degree-preserving merge; extend the isolated capture-merge test with distinct source intensities and verify fresh-context readback, unchanged source IDs/absolute-time behavior, and overlap handling.
- [x] Update checkerboard rendering to use each band's `cellSize` rather than fixed 7pt. Extend mounted pixel tests for legacy/low/high and mixed bands; unannotated time stays unchanged.
- [x] **GREEN:** Run both standalone tests plus `DriftingSurfaceTests` against a freshly built native module. Confirm no per-pixel or continuous-animation work was introduced.
- [x] Review only this task's diff; retain changes locally without committing unrelated dirty files.

## Task 2: Shared slider in existing cards

**Files:** Modify `Views/OffTaskEditor.swift`; extend `Tests/Native/DriftingHeaderLayoutTests.swift`, `Tests/Native/DriftingEditorResizeTests.swift`; create `Tests/Native/DriftingIntensityInputTests.swift`. Existing entry points remain in `Views/EditActualSessionView.swift` and `Views/TimelineItemDetailView.swift`.

**Interfaces:**
- `OffTaskEditor(configuration:startTime:endTime:color:)` stays unchanged.
- Slider accessibility label is `Drifting intensity`; value is percentage 0...100 backed by normalized intensity.
- Header contains Drifting label, preview, and existing Whole/Part selection; slider is the next independent full-width row. Replace the switch rather than adding a second enable control.
- Keep a local disabled draft for 0 → positive restoration within the open editor. Reconcile an external configuration change without reviving stale ranges. Do not change Store persistence until the enclosing Save action.

- [x] **RED:** Replace old switch-layout expectations with a visible slider below the header at 600pt and 340pt widths; coverage and slider remain inside bounds. Mounted input test changes slider to 0/50/100, checks bound draft and checkerboard preview, and asserts the original Store record is unchanged until Save.
- [x] Add input assertions for partial ranges surviving 50 → 0 → 50, explicit intensity changes replacing merged overrides, Cancel restoring stored value, and Save surviving a fresh ModelContext read.
- [x] Run native tests against current module and capture failure due to the absent slider before editor changes.
- [x] Implement independent slider row and shared preview; preserve existing compact coverage menu, add/remove-range controls, and validation. Keep the range source during endpoint changes and carry its intensity through resizing.
- [x] **GREEN:** Run input, header-layout, resize, and surface tests. Exercise all three entry points in an isolated in-memory fixture; each has the same control and correct Save/Cancel semantics. Assert no new slider appears in the Calendar canvas.
- [x] Review only this task's diff; retain changes locally.

## Task 3: Calendar-scoped themed controls and final verification

**Files:** Modify `Shared/Models/CustomAppearance.swift`, `Views/CalendarHeaderSurface.swift`, `Views/RootView.swift`, `Views/TimelineRootView.swift`, `Views/DayTimelineView.swift`, `Views/EditActualSessionView.swift`, `Views/TimelineItemDetailView.swift`, `Views/OffTaskEditor.swift`; extend `Tests/CustomAppearanceTests.swift`; create `Tests/Native/CalendarControlPaletteTests.swift`. Change other Calendar view files only for explicit button-blue overrides found by the scoped audit.

**Interfaces:**
- Add `CalendarBackgroundPolicy.controlPalette(selectedBackground:temporalBackground:systemColorScheme:) -> CalendarControlPalette?`, whose `accent: RGBColor` and `onAccent: RGBColor` reuse effective-background and foregroundRGB policies. Return nil for system appearance without a custom/temporal background.
- Add `View.calendarControlTint()` in the existing Calendar surface file, observing the current preferences. Apply it to Calendar navigation and its entry/detail sheets, plus independently presented Actual/Edit/Log cards.
- Prominent controls use palette accent fill and onAccent label; unselected controls remain distinguishable. In a system-colored sheet, use the existing pair member readable against that sheet, not a pale tint blindly inherited from the dark canvas.
- Preserve `.tint(.red)` on destructive buttons and semantic category/today/Nowline rendering. Replace explicit `.blue` only where it sets Calendar control selection color (e.g. Screen Time rail button).

- [x] **RED:** Add policy assertions for Sea Blue/Beige and Dark Green/Moss Green in light/dark, ordinary selected backgrounds, and system fallback. Mounted tests render buttons/slider/coverage in canvas-colored and system-sheet surfaces, assert visible selected state, readable label/fill, and no blue leakage in the themed controls.
- [x] Run the new policy and mounted tests to confirm failure before implementing the palette/modifier.
- [x] Implement the shared palette and scoped modifier. Audit Calendar buttons and sheets; avoid app-wide TabView tint changes or unrelated visual redesign.
- [x] **GREEN:** Run palette tests and all Drifting native tests in both color schemes, including narrow layout. Review rendered artifacts, not just source text; check destructive red and category/Nowline visuals remain unchanged.
- [x] Run the complete suite with `TMPDIR="$TASK_TMP" DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash Scripts/run-tests.sh`; report exact passed/failed counts and any unrelated failures.
- [x] Build macOS and then iOS Simulator sequentially with `xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug -destination 'platform=macOS' build` and `xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`.
- [x] Review the scoped final diff, request one independent final review under the execution skill, resolve actionable findings, and rerun affected checks. Record results and explicitly separate simulator/native evidence from untested real-device/iCloud behavior.

## Execution notes and self-review

- Native execution recommended: all three tasks share annotation/palette interfaces and touch existing dirty UI code, so one implementer should retain integration context.
- Create a validated per-task temporary directory before substituting TASK_TMP. Focused tests must use the dependency collection convention in `Scripts/run-tests.sh`; do not assume it accepts a test-name filter.
- Use in-memory containers and private appearance overrides only; verification does not require real user records, defaults changes, or app restart.
- Coverage checked against the approved spec: placement/layout, degree/cell mapping, legacy visual, whole/partial, save/cancel, clipping/move/resize/merge, themed controls, and verification each map to Tasks 1–3. Review Focus cases all have explicit tests.
- Implementation and the single independent review fix pass are complete. Final full suite: 75 passed, 0 failed; macOS and generic iOS Simulator builds passed. No new database columns or third-party dependencies were added.
- Execution deviations and deferred test-coverage minors are documented in `docs/diagnostics/2026-10-23-drifting-intensity.md`. In particular, new-range creation is tested through the real model operation rather than an unreliable synthetic plain-button click; 340pt checks cover the shared editor, not its complete action container.
