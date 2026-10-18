# Mac hour-guide endpoint and header edge — 2026-10-18

## User-visible correction

Horizontal hour guides stop at their former endpoint, 22 points before the calendar's right edge. Floating hour numbers, sessions and full-width paging retain their existing position/layering. The bright header seam came from the retained two-point header mask with its margin filler hidden; the header now paints to its outer edge. Footer behavior and unrelated session-drag edits were preserved.

Only the Mac guide renderer changed. It retains the original 25 hour positions, 1.25/0.75-point thickness, 0.3/0.12 opacity and existing past/future counterpart color policy. Guide-only masks update natively as pages move; no per-pixel SwiftUI state or extra buffered weeks were added. The iOS guide path remains unchanged.

## Evidence

- RED: `TimelineHourGuideClipTests` failed for a column at x600 in a 700-point calendar: actual width100, expected78.
- RED: native container header coverage assertion failed at its two-point outer mask.
- GREEN: pure endpoint tests passed across partial columns, offscreen columns and resize.
- GREEN: native floating-hour regression passed both swipe directions and week boundaries, fixed endpoints, interactive session probes, unchanged hour-number styling/offsets, resize and guide counterpart colors/thickness/opacity.
- Actual `NSViewRepresentable` integration passed: an offscreen test window (never ordered onscreen) mounted all21 guide views, checked -0.99/0/0.5/0.99 positions, replaced roots, and rechecked registration/clipping. No production records or app launch/restart involved.
- Existing native hour-label tests passed.
- Mac Debug and iOS Simulator builds succeeded.
- Full suite: 52 passed, 6 compile failures. CalendarStoreObservationTests, CalendarStoreSessionQueryTests, MatrixPersistenceTests, MatrixStoreTests, PlanActualAssociationTests and PlanArchiveTests remain blocked by SwiftData macro-plugin sandbox permissions. Not an all-green suite.
- Independent scoped review: no Critical/Important findings. Its wrapper-integration test observation was subsequently covered by the offscreen mounting/reload test above.
- Whitespace check passed. Live gesture frame timing and screenshot-level antialiasing were not measured.

Logs: `/tmp/daytimeline-guide-edge-FO0EPs/`.
