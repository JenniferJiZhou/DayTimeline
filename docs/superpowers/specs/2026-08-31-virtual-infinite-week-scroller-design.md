# Virtual Infinite Week Scroller Design

**Date:** 2026-08-31  
**Status:** Ready for implementation review  
**Scope:** Week Timeline horizontal navigation on iOS and macOS

## Goal

Replace the fixed five-week SwiftUI canvas with a virtualized, effectively infinite horizontal week scroller that behaves like this:

- A slow drag follows the finger or trackpad exactly and may stop between two weeks.
- A fast horizontal flick settles naturally to one complete adjacent week.
- Scrolling never reaches a visible first or last week during normal use.
- Only the visible week and a small prefetch window are rendered and loaded.
- The fixed hour gutter, vertical time position, deadlines, sessions, memos, drag-to-create, and existing appearance settings continue to work.

The change must remove the current five-week edge/recentering failure and improve interaction smoothness without reducing the existing visual detail.

## Why the Current Architecture Must Be Replaced

The current Week Timeline renders five weeks inside one SwiftUI horizontal `ScrollView`, observes its platform offset, applies custom target behavior, and recenters only when an edge week is both idle and precisely aligned. This creates three structural problems:

1. A slow scroll may stop at the edge without satisfying the alignment condition, leaving no additional content.
2. SwiftUI repeatedly participates in layout while a very wide, nested horizontal/vertical timeline moves.
3. Custom target correction competes with the platform's own deceleration, producing an artificial transition.

Adding more buffered weeks only delays the boundary and increases layout cost. The new design therefore virtualizes week pages rather than extending the existing canvas.

## Interaction Contract

### Slow drag

- While the pointer, finger, or trackpad gesture is active, horizontal movement is one-to-one with the platform scroll view.
- When released below the fast-flick threshold, the platform's proposed resting position is accepted unchanged.
- The viewport may remain at any fractional week offset, including a 50/50 split between adjacent weeks.
- A slow drag can continue through many weeks without a visible reset or boundary.

### Fast flick

- A gesture is eligible for snapping only when horizontal intent dominates vertical intent by at least 15%.
- A flick snaps when normalized horizontal velocity reaches `0.90` week widths per second.
- Direction comes from the final horizontal velocity: left advances one week; right returns one week.
- A single flick moves at most one week from the week that was dominant when the gesture began. It never skips several weeks because of a large velocity value.
- The animation uses the native deceleration curve. The implementation adjusts the platform's proposed resting offset instead of running a second SwiftUI animation after scrolling ends.

### Keyboard, accessibility, and commands

- Existing “Now” behavior remains available and moves to the current week without exposing virtual-index mechanics.
- VoiceOver exposes the currently dominant week's date range and previous/next week actions.
- Trackpad, mouse wheel, touch, and keyboard navigation converge on the same logical week-index policy.

## Recommended Architecture

### 1. Shared logical week model

Introduce a pure `VirtualWeekIndexPolicy`:

- Logical week `0` is the Monday containing the feature's base date.
- Any signed logical index maps to a Monday with calendar week arithmetic.
- The native collection uses a large centered index space and converts collection indices to signed logical indices.
- When the native index approaches a safety margin, the base index/date is rebased with an offset-preserving transaction. The visible date and pixel position do not change.

The native collection exposes 20,001 logical items centered at item 10,000. This is large enough for normal scrolling while keeping arithmetic and content size stable. Rebase occurs within 250 items of either end, so no user-visible boundary is reachable.

### 2. Native virtualized horizontal collection

Create a shared SwiftUI-facing `VirtualWeekScroller` interface with two platform adapters:

- iOS: `UICollectionView` with a horizontal custom flow layout and reusable hosting cells.
- macOS: `NSCollectionView` inside a configured `NSScrollView`, with reusable `NSHostingView` items.

Each native item represents exactly one week-width viewport. Collection reuse ensures that only visible and adjacent pages own SwiftUI page trees.

The adapters publish:

- dominant logical week index;
- fractional horizontal offset within the dominant week;
- interaction/deceleration state;
- visible logical index set;
- vertical offset of the active page.

They consume:

- a stable base week;
- cached week snapshots keyed by Monday;
- explicit navigation requests such as “Now”;
- appearance values and interaction callbacks.

No horizontal offset is written into top-level SwiftUI `@State` on every frame. Native scrolling remains native; SwiftUI receives coalesced semantic changes only when the dominant week, visible index set, or interaction state changes.

### 3. Native fast-flick settling

Add a pure `ConditionalWeekSnapPolicy` shared by both adapters.

On iOS, the custom collection layout modifies `targetContentOffset` only for an eligible fast flick. Slow gestures return the proposed offset untouched.

On macOS, a small `NSScrollView` subclass records recent horizontal deltas and timestamps during live and momentum scrolling. At the end of the gesture it applies the shared snap decision and animates the clip view to the target using the platform animator. Slow gestures retain the natural resting offset.

The policy receives literal geometry and velocity values, making thresholds, direction, dominance, and one-week maximum independently testable.

### 4. Week page extraction

Extract one reusable `WeekTimelinePage` from the current monolithic `WeekColumnTimelineOverview`. A page owns:

- the seven weekday/task headers;
- one vertically scrolling seven-day time grid;
- the seven memo footers;
- all current session selection, task completion, edit, delete, and drag-to-create callbacks.

The fixed hour gutter remains outside the horizontally moving collection. The active page reports vertical offset to the gutter. Newly displayed neighboring pages are initialized to the same vertical offset, so revealing half of another week does not show a mismatched time range.

During vertical scrolling, visible neighboring pages receive coalesced offset updates. The synchronization is disabled while a neighboring page is itself the active vertical gesture owner, preventing feedback loops.

### 5. Data window and caching

Introduce `WeekTimelineSnapshotCache`, owned by `WeekTimelineView`:

- Cache key: Monday start date.
- Active window: visible weeks plus two weeks of prefetch on each side.
- Load strategy: one interval query covering all missing adjacent weeks, then group scheduled occurrences, actual sessions, deadlines, and memos by day.
- Eviction: retain at most nine week snapshots, always preserving visible weeks.
- Invalidation: calendar-store changes invalidate affected dates; appearance changes do not reload data.

The cache runs date calculation and grouping outside the scroll callback. SwiftUI receives immutable week snapshots. Native cells never query `CalendarStore` directly while scrolling.

### 6. State ownership

`WeekTimelineView` remains the feature owner and holds the selected week/date, display mode, sheets, and editing routes.

`VirtualWeekScroller` owns only viewport mechanics. The dominant week updates `anchorDate` at most once per crossed week. A fractional slow-scroll position does not continuously rewrite the anchor date.

`WeekTimelinePage` owns page-local presentation state such as collapsed deadline days and temporary memo hiding. State keys use normalized dates so reused cells cannot leak state into another week.

## Platform Details

### iOS

- Use `UICollectionViewFlowLayout` with fixed page-sized items, zero spacing, directional lock, and prefetching enabled.
- Do not set `isPagingEnabled`; it would force slow gestures to snap.
- Override the target-offset decision for fast flicks only.
- Use reusable hosting cells with stable logical-week identities.

### macOS

- Use `NSCollectionViewFlowLayout` with fixed page-sized items and zero spacing inside `NSScrollView`.
- Preserve precise trackpad deltas and native momentum.
- Record only a short recent-velocity window so a slow drag followed by a gentle release is not incorrectly classified as a flick.
- Use native clip-view animation only after a qualifying flick.

## Error and Edge Handling

- Calendar arithmetic failure keeps the last valid page and ignores the invalid navigation request.
- Missing snapshots render the calendar grid and a lightweight loading state, never an empty black page or stale data from a reused cell.
- Rebase is forbidden during an active touch/trackpad gesture. If the safety margin is reached during interaction, rebase occurs immediately after interaction ends with exact pixel compensation.
- Window resizing preserves the fractional logical position by converting the old offset to week units before applying the new page width.
- Switching between List and Timeline preserves the dominant week.
- “Now” cancels pending snap state before navigating.

## Files and Component Boundaries

Expected new files:

- `Shared/Utils/VirtualWeekIndexPolicy.swift`
- `Shared/Utils/ConditionalWeekSnapPolicy.swift`
- `Shared/Utils/WeekTimelineSnapshotCache.swift`
- `Views/VirtualWeekScroller.swift`
- `Views/VirtualWeekScroller+iOS.swift`
- `Views/VirtualWeekScroller+macOS.swift`
- `Views/WeekTimelinePage.swift`

Expected modifications:

- `Views/WeekTimelineView.swift`
- `Shared/Stores/CalendarStore.swift` only if a missing interval query is required
- `DayTimeline.xcodeproj/project.pbxproj`
- focused standalone policy tests and existing appearance/interaction regression tests

The platform adapters must not contain calendar-data business logic. The snapshot cache must not contain scroll-view behavior. The page view must not know collection indices.

## Migration Strategy

1. Add and test virtual-index, cache-window, and conditional-snap policies.
2. Extract a single-week page while keeping the existing Week Timeline active; verify visual parity.
3. Implement the iOS and macOS virtual collection adapters behind one interface.
4. Connect immutable week snapshots and vertical-offset synchronization.
5. Switch Week Timeline to the new scroller.
6. Remove the five-week buffer, custom `WeekScrollTargetBehavior`, offset bridge, and edge recentering only after parity tests pass.

There will be no runtime toggle or permanent duplicate implementation. The old path remains temporarily during development only to support comparison, then is removed.

## Verification and Acceptance Criteria

### Pure policy tests

- Logical indices map to the correct Monday across month/year boundaries and daylight-saving transitions.
- Rebase preserves the visible logical date and fractional offset.
- Slow distance with low velocity returns free scrolling.
- Fast left/right flicks snap exactly one adjacent week.
- Predominantly vertical gestures never trigger horizontal snap.
- Cache windows include visible weeks plus prefetch and evict outside the nine-week limit.

### Build and regression

- All existing standalone appearance, session-surface, deadline, hierarchy, and timeline-interaction suites pass.
- Fresh macOS and iOS Simulator builds pass.
- Existing List mode, “Now”, quick calendar, session editing, deadline completion/folding, memo editing, and drag-to-create remain functional.

### Runtime acceptance

- Slowly drag to a 50/50 week split, release, and verify it remains fractional.
- Continue slowly through at least twelve weeks in each direction without reaching a boundary or observing a reset.
- Flick rapidly left and right and verify a natural native settle to exactly one complete adjacent week.
- Alternate slow drags and fast flicks without direction errors or double snaps.
- Verify vertical time position remains matched while two weeks are partially visible.
- Repeat with Clean and Ember session styles and all calendar backgrounds.
- Performance sampling during a ten-second horizontal gesture must show no repeated calendar-store interval queries and no per-frame top-level SwiftUI state writes.

## Non-Goals

- Changing Day view navigation.
- Changing category colors, opacity, textures, or deadline retention.
- Adding month/day zoom gestures.
- Reproducing private Apple Calendar implementation details exactly.

The goal is matching the requested interaction contract using public platform behavior and virtualized content.
