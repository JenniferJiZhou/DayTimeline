# macOS Week session endpoint — 2026-10-18

## Requested behavior

Sessions should stop at the horizontal hour-guide endpoint, before the floating hour numbers. Keep the existing numbers, background colors, header/footer placement and horizontal paging geometry.

## Change

- The existing native body mask now ends at `calendar width − 22`, matching the guides. Page hosts and their stride remain full-width, so partial-week scrolling does not introduce gaps or misalign the weekday headers.
- The native scroll view stops mouse hit testing into session/creation descendants in that clipped strip. It remains the scroll responder there. Visible sessions immediately inside the endpoint stay interactive.
- The existing background beneath the body remains visible in the strip; no opaque covering rail was added. Its day is now sampled at the same22-point endpoint, not the previous2-point edge trim. This avoids a premature Today/Tomorrow color switch just after a week boundary.
- Header/footer geometry, hour-number styling/position, session durations and stored records are unchanged. This is viewport clipping, not per-frame SwiftUI card resizing. Day/Compare already bound their session widths to their guide widths; no iOS behavior was changed.
- Previous uncommitted Habits fixes were preserved.

## Verification

- RED: the updated native floating-hour test failed against the original body mask because sessions extended past x678 in a700-point calendar.
- Native tests cover both horizontal directions and week boundaries, fixed guide/session endpoints, hits immediately inside/outside the endpoint, resize700→420, disabling labels, vertical tracking and actual SwiftUI guide-wrapper mounting.
- Background mutation RED: restoring the old2-point day sample produced `[247,244,213,255]` (Beige) instead of Sea Blue beside today's visible endpoint. The pixel test checks position0.02→0.04→0.02, so the gutter changes only when the next day reaches the actual visible endpoint, and switches back correctly.
- Creation-surface native regression passes with its production source and autoscroll policy linked directly.
- Full standalone suite:68 passed,0 failed. Native tests are separate from that runner.
- Final rebuilt native floating-hour and hour-label/color tests passed; the earlier Habits rendered alignment regression also passed against the new app module. macOS Debug and iOS Simulator builds succeeded.
- Independent review's exposed-gutter color finding was reproduced and fixed; no blocking issue remained. The pixel sample uses a six-hour margin from the moving time split to avoid midnight antialiasing flakiness.

Artifacts: `/tmp/daytimeline-session-edge-Pb42Hj/`. The running production app was not restarted; no production store was opened by these native fixtures. Live gesture frame timing and actual card-corner appearance were not measured.
