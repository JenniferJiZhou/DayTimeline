# Floating Mac calendar hour digits — 2026-10-17

## Change

Mac Week uses background → session canvas → transparent, click-through hour digits. The calendar no longer reserves an opaque hour-number rail. Header, body, footer and page stride share the full viewport width; digits retain their existing 22-point right-edge placement, font, Nowline ink and 0.68 opacity. This widens each of the seven columns by 22/7 points relative to the previous reserved-gutter layout. Gesture/settling policy, page count and loading behavior are unchanged. Day/Compare already use transparent digit overlays; no Day or iOS implementation was edited.

## Verification

- Initial native RED: session viewport stopped before the number area.
- Boundary RED after the first clipping adjustment: at logical position 0.99, a widened viewport with the old reduced page stride exposed a missing trailing strip. Unified full-width bands resolve it without adding pages.
- `Tests/Native/MacTimelineFloatingHoursTests.swift`: PASS. Real native container, clipping/layer order, interactive button probes beneath digits, both directions including ±0.97/±0.99/±1.0, resize, and vertical tracking. Fixture geometry was corrected to the existing 38-point opaque header surface; no production digit positioning was changed to accommodate the test.
- `Tests/Native/MacTimelineHourLabelsTests.swift`: PASS. Shared Nowline color, font, stroke, opacity, background choices, pinned placement, vertical offsets and click-through retained.
- Mac Debug build: succeeded.
- Full `Scripts/run-tests.sh`: 51 passed, 6 compile failures. CalendarStoreObservationTests, CalendarStoreSessionQueryTests, MatrixPersistenceTests, MatrixStoreTests, PlanActualAssociationTests and PlanArchiveTests were blocked by `sandbox_apply: Operation not permitted` and unavailable SwiftData macro implementation. Not an all-green suite.
- Scoped independent review: no remaining Critical/Important findings after the page-width correction.
- Whitespace check passed. No production store writes or app restart; native tests do not launch the production app. Live gesture feel, pixel rendering and frame timing were not measured.

## Non-blocking review observations

- The former gutter-only wheel forwarding threshold still uses the full `gridWidth`. Normal body scrolling now reaches the full-width native scroll view directly; wheel fallback from header/footer edges was not changed or separately validated.
- Follow-up 2026-10-18: the two-point header-edge trim exposed a bright seam in the user's screenshot. It has now been removed from the header only, and horizontal guides independently stop before the number area. See `2026-10-18-hour-guide-endpoint-verification.md` for fresh verification.

Logs: `/tmp/daytimeline-floating-hours-IGliWZ/`.
