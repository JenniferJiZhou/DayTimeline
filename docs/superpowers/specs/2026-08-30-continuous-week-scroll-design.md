# Continuous Week Scroll and Header Refinement Design

Date: 2026-08-30

## Goal

Make the Week Timeline feel like one continuous horizontal calendar instead of a sequence of disconnected pages. Slow movement must permit a resting position between weeks, while a decisive long or fast gesture must settle naturally on the previous or next week. At the same time, make the two header bands visually identical, enlarge the weekday/date labels, and show task folding controls only when they are useful.

## Scope

- Apply continuous horizontal week navigation to Week Timeline mode only.
- Keep Week List mode vertically scrolling and unchanged except for the already-established completed-task hiding behavior.
- Remove the previous/next-week arrow buttons after gesture navigation is available.
- Preserve the Week mode picker, month title, quick-calendar button, List button, and Now button.
- Do not delete completed deadlines. They remain persisted and are merely hidden from Week views.

## Header Surface

The current toolbar and weekday strip both use `thinMaterial`, but they sit in different compositing and scrolling contexts. Material therefore samples different backing pixels and produces visibly different gray values.

Replace these independent materials with one shared, opaque calendar-header surface token. For a custom calendar background, derive an opaque surface color from the selected background choice and its light/dark color scheme. For Follow System, use the platform's secondary system background color. Both the toolbar and the complete weekday/task strip must use this exact resolved color, with no additional material layer on individual weekday columns.

The toolbar-to-weekday transition has no separator. Day-column dividers and the bottom boundary above the hourly grid remain because they communicate calendar structure.

## Weekday and Date Typography

Render weekday and day number on one baseline, for example `Mon 24`.

- Weekday: title-level size with semibold weight.
- Day number: body-level size with medium weight and secondary foreground color.
- Today indicator remains a small blue dot after the date.
- Increase the single-line day-header height only enough to preserve comfortable vertical centering; do not restore the previous two-line height.

## Deadline Display and Folding

Only incomplete deadlines are visible in the Week Timeline header. Completion changes persistence state but does not delete the deadline.

For each day:

- Zero to three incomplete deadlines: show all and no folding control.
- More than three incomplete deadlines, expanded state: show all followed by a centered up chevron.
- More than three incomplete deadlines, collapsed state: show the first three followed by a centered down chevron.
- Default state is expanded, matching the current behavior of immediately showing the day's tasks.
- Folding state is keyed by normalized day, so each day can be folded independently.
- Completing a task recomputes the count immediately. If the remaining count drops to three or fewer, remove the chevron and show all remaining tasks.

Header height calculation must use the same rules as rendering so completed or hidden rows never reserve blank vertical space.

## Continuous Week Model

Replace the fixed seven-day render window with a rolling five-week window:

- Two weeks before the focused week.
- The focused week.
- Two weeks after the focused week.

Each week occupies exactly one visible calendar width and contains seven equal day columns. The horizontal content is therefore a continuous 35-day strip. The existing weekday headers, deadline rows, hourly grid, sessions, and memo footer share one horizontal offset so columns cannot drift out of alignment.

When scrolling approaches either buffered edge, shift the five-week window by one or more weeks and compensate the content offset by the same number of week widths. This recentering happens outside the user's visible area and must not create a jump.

## Fixed Time Gutter

The hourly label gutter stays pinned to the left edge while the 35-day strip moves behind it. The corner above the gutter uses the same shared header surface. Horizontal offset observation applies an equal counter-offset to the gutter portions that live inside the horizontal scroll container, while vertical movement remains controlled by the existing single vertical timeline scroll.

This preserves one vertical scroll position for every visible week and avoids separate week pages drifting to different hours.

## Gesture and Settling Behavior

Use the native horizontal scroll view for direct manipulation and deceleration. Do not replace it with a paged `TabView`.

At gesture end, a custom scroll-target policy evaluates horizontal travel and velocity:

- Slow movement shorter than 75% of one week width: retain the native projected stopping position, including a half-week position.
- Movement reaching at least 75% of one week width: settle to the adjacent week in the gesture direction even when release velocity is low.
- Horizontal release velocity reaching at least 0.9 week widths per second: settle to the adjacent week even when physical translation is shorter.
- Predominantly vertical movement: never trigger week navigation.
- A settled target uses a low-bounce spring/ease-out animation and never skips more than one week per gesture.

Distance and velocity are normalized by the current week width so resizing does not change the gesture's feel. Horizontal intent requires the horizontal magnitude to exceed the vertical magnitude by at least 15%. These values live in a dedicated interaction policy rather than in the view. Tests cover direction, distance, velocity, vertical rejection, and single-week clamping. The initial values may be tuned after visual testing without restructuring the calendar.

## Focused Week and Month Title

Keep a local focused-week value separate from the rolling window while the gesture is active.

- During free scrolling, derive the candidate focused week from the week nearest the viewport center.
- When scrolling comes to rest, update `anchorDate` to that focused week without rebuilding the visible content at a different offset.
- The toolbar month title follows the focused week. A week within one month shows one month; a cross-month week shows both months.
- The Now button recenters the strip on the current week and retains the existing vertical jump-to-current-time behavior.
- Selecting a date still switches to Day view for that date.

## Platform Behavior

Use SwiftUI's scroll-position and custom target behavior APIs available at the existing iOS 17 and macOS 14 deployment targets. Platform-specific event monitoring may be used only as a narrow fallback for trackpad velocity data; the date-window, target-selection, and recentering policies remain shared.

Mouse-wheel/trackpad horizontal scrolling on macOS and touch dragging on iOS must produce the same direction: left reveals the next week, right reveals the previous week.

## State and Data Flow

1. `WeekTimelineView` owns the focused week and creates the rolling week-start sequence.
2. The timeline overview receives the multiweek day data plus the focused-week binding.
3. Horizontal offset updates the candidate centered week without mutating stored calendar data.
4. Gesture-end policy chooses free rest or an adjacent-week target.
5. After settling, the focused week updates `anchorDate`, which updates the month title and external calendar state.
6. Buffer recentering changes the rendered week range and compensates the offset atomically.

No deadline, session, event, or memo records are duplicated. Multiweek views are derived occurrences from the existing store queries.

## Failure and Edge Handling

- If calendar date arithmetic fails, keep the last valid five-week window and focused week.
- Ignore horizontal settling while the quick-calendar sheet is active.
- Preserve existing vertical scrolling and blank-timeline drag creation. Horizontal navigation only claims gestures whose horizontal component clearly dominates.
- If content width is temporarily zero during layout, defer initial positioning until a valid width is available.
- Repeated appearance or size changes must not trigger multiple recenter operations.
- Resizing the window preserves the focused week and recalculates the equivalent offset for the new week width.

## Testing

### Unit tests

- Shared header surface resolves deterministically for system, light custom, and dark custom backgrounds.
- Deadline header row count and chevron visibility for 0, 1, 3, and 4+ incomplete tasks, including completion transitions.
- Rolling window produces five consecutive Monday-based weeks centered on the focused week.
- Gesture policy distinguishes slow/short free rest, long drag, fast flick, vertical-dominant input, and clamps navigation to one week.
- Offset recentering preserves the same visible date after buffer shifts and window resizing.

### Integration and visual checks

- Toolbar and weekday strip match exactly under every background choice.
- Slow dragging can stop with two neighboring weeks visible.
- Long/fast gestures settle smoothly without a visible content rebuild.
- Hour labels remain fixed and vertically aligned while moving across buffered weeks.
- Header, hourly grid, sessions, tasks, and memo footer remain horizontally aligned.
- Now, quick calendar, date selection, vertical scrolling, session selection, and drag-to-create continue to work.
- Week List mode remains vertical and does not acquire the continuous gesture.

## Acceptance Criteria

- No visible color difference exists between the toolbar and weekday/task strip.
- Weekday and date are visibly larger and remain on one line.
- A folding chevron appears only when a day has more than three incomplete deadlines.
- Slow horizontal movement supports partial-week resting positions.
- Long or fast movement settles naturally to exactly one adjacent week.
- Navigation direction is left for next week and right for previous week.
- Previous/next arrow buttons are removed.
- Continuous scrolling does not disturb vertical position, fixed hour labels, or timeline interactions.
