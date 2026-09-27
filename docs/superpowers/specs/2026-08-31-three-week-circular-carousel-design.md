# Three-Week Circular Calendar Scroller Design

## Status

Proposed replacement for the current virtual week collection. This design must be reviewed before implementation.

## Problem

The current week timeline uses a 20,001-item native collection whose visible cells each host a complete SwiftUI week page and an independent vertical scroll view. It has three observed failures:

1. A content update calls `reloadData()` on the entire virtual collection, causing long stalls and full-screen loading states.
2. Neighboring weeks are deliberately not prepared while horizontal interaction is active, so a page can become visible before its data exists.
3. Vertical synchronization accepts updates only from the dominant week, so scrolling the other visible week is ignored. On macOS, snap velocity is sampled after scroll momentum ends and is therefore often too small to trigger snapping.

## Goals

- Slow horizontal movement follows the finger or trackpad continuously and may remain between two weeks without forced snapping.
- A quick horizontal flick snaps to exactly one adjacent week with a short, natural animation.
- The calendar can continue indefinitely in either direction without a finite visible boundary.
- When two weeks are partially visible, their vertical position is always identical.
- The current week is immediately available. Only the neighbor required by an active horizontal gesture is prepared.
- No full-screen loading overlay appears during week navigation.
- A week content change updates only its live slot and never reloads a large virtual collection.

## Non-goals

- Preserving the current 20,001-item collection implementation.
- Adding momentum to a slow release. A slow release stops at the finger's final fractional position.
- Rendering more than the three weeks required for the circular window.
- Changing the visual design of events, tasks, headers, or the fixed time gutter.

## Architecture

### Continuous logical position

The carousel owns one `Double` logical position. Integer values represent complete week boundaries and fractional values represent an in-progress position between weeks. For example, `12.35` means week 12 is 65% visible and week 13 is 35% visible.

The logical position is the source of truth for the month title, dominant week, visible weeks, and page transforms. It is not derived from a large collection index.

### Three circular slots

Only three page slots exist: previous, center, and next. Each slot hosts a logical week snapshot and can be reassigned without destroying the carousel container.

When the logical position crosses a full boundary, the slots rotate and the physical horizontal translation is silently recentered by one page width. The logical position does not change during this recentering, so the pixels under the finger remain stationary. This rotation may occur during an active slow drag, which permits continuous travel across any number of weeks.

At rest on a fractional position, the two visible weeks remain loaded. The third slot is the buffer on the side most likely to be needed next.

### One vertical scroll source

The timeline body has exactly one vertical scroll container. The three horizontally positioned week canvases are children of that shared vertical content rather than separate vertical scroll views.

The fixed hour gutter observes the same vertical offset. Headers and footers do not scroll vertically. Their three horizontal slots use the same logical horizontal position as the timeline canvases. This makes vertical alignment structural: there is no cross-page vertical synchronization message and no concept of a dominant vertical source.

### Platform gesture driver

A small native driver handles horizontal intent while leaving vertical gestures, taps, and timeline item interactions intact.

- On iOS, horizontal intent is recognized after total movement reaches 8 points and horizontal displacement is at least 1.15 times vertical displacement. A vertical gesture remains owned by the single vertical scroll view.
- On macOS, horizontal trackpad deltas update the logical position directly. Vertical-dominant wheel events continue to the vertical scroll view.
- The driver records the final meaningful input samples before finger lift. It never bases snap decisions on the velocity after native momentum has ended.

The gesture driver only reports normalized horizontal displacement, final input velocity, and interaction lifecycle. It does not load calendar data or construct views.

## Interaction state machine

The carousel has five explicit states:

1. `idle(position)` — no gesture or animation.
2. `tracking(startPosition)` — horizontal intent has been established and movement follows input exactly.
3. `free(position)` — a slow gesture ended at a fractional position; no animation runs.
4. `snapping(from, target)` — a fast flick animates to one adjacent integer week.
5. `recentering(anchor)` — an instantaneous internal slot rotation that preserves visible pixels, followed immediately by the prior state.

Snap rules:

- Normalize input velocity to pages per second.
- Require horizontal velocity to be at least 1.15 times vertical velocity.
- Below 0.65 pages per second, keep the exact fractional position.
- At or above 0.65 pages per second, target the adjacent boundary in the flick direction.
- The target can be at most one week away from the gesture's start boundary.
- Use a short ease-out animation, initially 0.20 seconds, with no extra bounce.

## Data flow and loading

The settled current week is always present.

1. When horizontal intent first points left or right, request only that logical neighbor.
2. Construct one immutable `WeekTimelineSnapshot` from the existing in-memory calendar store.
3. Insert the snapshot into its circular slot without rebuilding the other slots.
4. If the user reverses direction before release, request the opposite neighbor then.
5. When a full boundary is crossed, rotate slots and request the new leading neighbor.
6. Evict snapshots outside the three-slot working set after rotation.

The existing calendar grid remains visible while a neighbor snapshot is being filled. A missing neighbor may temporarily show an empty grid but never replaces the whole calendar with a loading spinner.

If one-week snapshot construction exceeds one display frame in profiling, the second implementation stage will add a plain-value week index updated when the store changes. It will not reintroduce multi-week eager rendering.

Store changes invalidate only logical weeks intersecting the changed date interval. If the store cannot provide that interval, only the three live snapshots are rebuilt.

## Month title and navigation

The title uses the two weeks currently visible at the fractional position. If both belong to one month it shows that month; if they cross a month boundary it shows both months.

`Now`, date-picker navigation, and switching from List to Timeline set the logical position directly. Non-animated navigation replaces the three snapshots around the target. Animated navigation uses the same one-week snap animation only when the target is adjacent; distant navigation changes immediately rather than animating through intermediate weeks.

## Two-stage delivery

### Stage 1: interaction proof

Build the circular slot controller, shared vertical scroll structure, gesture state machine, and lightweight deterministic week canvases. Do not connect production calendar queries yet.

Stage 1 must demonstrate:

- slow fractional dragging without snap;
- fast one-week snap in both directions;
- invisible recentering across at least 100 consecutive week boundaries;
- one shared vertical position while two weeks are visible;
- correct horizontal-versus-vertical gesture ownership.

The proof code is not considered production-ready until these checks pass.

### Stage 2: production integration

Connect real `WeekTimelineSnapshot` data and existing week content views. Remove the old virtual collection and independent vertical-scroll bridges. Profile snapshot construction and verify that data insertion changes only one circular slot.

## Verification

### Unit tests

- Logical-to-physical slot mapping before and after rotations.
- Pixel-preserving recenter calculations for positive and negative travel.
- Slow release remains fractional.
- Fast flick targets one adjacent week and never skips two.
- Vertical-dominant gestures never trigger horizontal movement or snap.
- Loading requests contain only the directional neighbor.
- Reversal requests the opposite neighbor without duplicating the current week.
- Cache retention never exceeds three logical weeks after settling.

Tests are written and observed failing before production implementation.

### Integration checks

- Exactly three week page hosts exist during navigation.
- No collection-wide `reloadData()` path remains.
- At a 50/50 week split, vertical scrolling from any visible calendar area moves both week canvases and the gutter with an offset difference no greater than 1 point.
- A slow drag released at 35% remains within 2 points of its release position.
- A fast flick settles at the adjacent week within the short snap animation and does not show a full-screen loading state.
- Repeated direction changes do not show the wrong logical dates.
- Day remains the default app launch mode.

### Runtime performance checks

- Navigate through 100 week boundaries in each direction without reaching an edge.
- Run rapid alternating flicks and slow fractional drags with real events and tasks.
- Record slot construction counts and snapshot-build duration.
- Treat any main-thread stall longer than 50 ms during horizontal interaction as a failed check requiring investigation before delivery.
- Verify on both an iOS simulator/device gesture path and a macOS trackpad path; build success and policy tests alone are not sufficient evidence.

## Removal of the current implementation

After Stage 2 passes, remove the 20,001-item virtual index policy, collection reload behavior, multi-page vertical sink hub, and five/nine-week snapshot window. The old implementation must not remain as a second active path.
