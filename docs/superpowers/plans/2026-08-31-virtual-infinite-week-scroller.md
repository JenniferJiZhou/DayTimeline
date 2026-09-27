# Virtual Infinite Week Scroller Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the fixed five-week SwiftUI Week Timeline with a native, virtualized, effectively infinite scroller where slow movement remains free and fast horizontal flicks settle to one adjacent full week.

**Architecture:** A shared logical-index and snap-policy layer drives platform-specific `UICollectionView` and `NSCollectionView` adapters. Reusable native cells host one extracted SwiftUI week page, while a bounded snapshot cache batches CalendarStore interval queries for visible and prefetched weeks. Semantic week/visibility changes cross into SwiftUI; per-frame horizontal offsets remain inside the native adapters.

**Tech Stack:** Swift 5, SwiftUI, SwiftData, Foundation, CoreGraphics, UIKit/UICollectionView on iOS 17+, AppKit/NSCollectionView on macOS 14+, standalone Swift policy tests, Xcode 17 toolchain.

**Spec:** `docs/superpowers/specs/2026-08-31-virtual-infinite-week-scroller-design.md`

## Global Constraints

- Slow horizontal release must accept the native proposed resting position and may remain fractional between weeks.
- A fast flick requires at least `0.90` week widths/second and 15% horizontal dominance.
- A qualifying flick settles at most one adjacent week in its velocity direction.
- The logical native range contains 20,001 items centered at 10,000 and rebases within 250 items of either edge.
- Only visible weeks plus two prefetched weeks on each side are loaded; at most nine snapshots are retained.
- The left hour gutter remains fixed and vertically synchronized with visible pages.
- Existing List mode, Now, quick calendar, deadline folding/completion, session editing, memo editing, and drag-to-create behavior remain intact.
- Do not change colors, opacity, textures, deadline retention, or Day view navigation.
- Do not add third-party dependencies.
- The project directory is not a Git repository. Replace commit steps with explicit verification checkpoints; do not initialize Git.

---

## File Structure

- Create `Shared/Utils/VirtualWeekIndexPolicy.swift`: item/logical/date mapping, edge detection, and exact rebase compensation.
- Create `Shared/Utils/ConditionalWeekSnapPolicy.swift`: shared slow/free versus fast/one-week settling decision.
- Create `Shared/Utils/WeekSnapshotWindowPolicy.swift`: visible/prefetch/retention index decisions.
- Create `Tests/VirtualWeekIndexPolicyTests.swift`, `Tests/ConditionalWeekSnapPolicyTests.swift`, and `Tests/WeekSnapshotWindowPolicyTests.swift`: literal deterministic policy coverage.
- Create `Shared/Models/WeekTimelineSnapshot.swift`: immutable week/day/item presentation snapshots shared by pages and cache.
- Create `Shared/Utils/WeekTimelineSnapshotCache.swift`: batch-load, grouping, invalidation, and nine-week retention.
- Create `Views/WeekTimelinePage.swift`: one reusable seven-day page with sticky task header, vertical grid, memo footer, and all current interactions.
- Create `Views/VirtualWeekScroller.swift`: cross-platform SwiftUI-facing input/output contract and conditional platform routing.
- Create `Views/VirtualWeekScroller+iOS.swift`: `UICollectionView` adapter, reusable hosting cell, target-offset override, prefetch reporting, resizing, and rebase.
- Create `Views/VirtualWeekScroller+macOS.swift`: `NSCollectionView` adapter, scroll-wheel velocity capture, conditional native settling, resizing, and rebase.
- Modify `Views/WeekTimelineView.swift`: own cache/routes, use the virtual scroller, and remove the five-week canvas.
- Remove `Views/WeekScrollOffsetBridge.swift` and its project references only after the new path passes parity verification.
- Modify `DayTimeline.xcodeproj/project.pbxproj`: register new production sources and remove the obsolete bridge.

---

### Task 1: Logical Week Index and Rebase Policy

**Files:**
- Create: `Shared/Utils/VirtualWeekIndexPolicy.swift`
- Create: `Tests/VirtualWeekIndexPolicyTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `MondayFirstWeekPolicy.weekStart(containing:calendar:)`.
- Produces: `VirtualWeekRebase`, `VirtualWeekIndexPolicy.collectionIndex(forLogicalIndex:)`, `logicalIndex(forCollectionIndex:)`, `weekStart(forLogicalIndex:baseWeekStart:calendar:)`, `needsRebase(collectionIndex:)`, and `rebase(collectionIndex:fractionalPageOffset:)`.

- [ ] **Step 1: Write the failing index/date/rebase test**

```swift
import Foundation

@main
enum VirtualWeekIndexPolicyTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let base = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2))!

        assert(VirtualWeekIndexPolicy.itemCount == 20_001)
        assert(VirtualWeekIndexPolicy.centerCollectionIndex == 10_000)
        assert(VirtualWeekIndexPolicy.collectionIndex(forLogicalIndex: -3) == 9_997)
        assert(VirtualWeekIndexPolicy.logicalIndex(forCollectionIndex: 10_004) == 4)
        assert(VirtualWeekIndexPolicy.weekStart(
            forLogicalIndex: 1,
            baseWeekStart: base,
            calendar: calendar
        ) == calendar.date(from: DateComponents(year: 2026, month: 3, day: 9)))
        assert(VirtualWeekIndexPolicy.needsRebase(collectionIndex: 249))
        assert(!VirtualWeekIndexPolicy.needsRebase(collectionIndex: 250))

        let rebase = VirtualWeekIndexPolicy.rebase(
            collectionIndex: 180,
            fractionalPageOffset: 0.35
        )
        assert(rebase.newCollectionIndex == 10_000)
        assert(rebase.logicalIndexDelta == -9_820)
        assert(rebase.preservedFractionalPageOffset == 0.35)
    }
}
```

- [ ] **Step 2: Run the test to verify RED**

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineVirtualIndexRedCache \
xcrun swiftc Shared/Utils/TimelineLayout.swift \
Tests/VirtualWeekIndexPolicyTests.swift \
-o /tmp/VirtualWeekIndexPolicyTests
```

Expected: compilation fails because `VirtualWeekIndexPolicy` does not exist.

- [ ] **Step 3: Implement the minimal policy**

```swift
import Foundation

struct VirtualWeekRebase: Equatable {
    let newCollectionIndex: Int
    let logicalIndexDelta: Int
    let preservedFractionalPageOffset: Double
}

enum VirtualWeekIndexPolicy {
    static let itemCount = 20_001
    static let centerCollectionIndex = 10_000
    static let safetyMargin = 250

    static func collectionIndex(forLogicalIndex index: Int) -> Int {
        centerCollectionIndex + index
    }

    static func logicalIndex(forCollectionIndex index: Int) -> Int {
        index - centerCollectionIndex
    }

    static func weekStart(
        forLogicalIndex index: Int,
        baseWeekStart: Date,
        calendar: Calendar
    ) -> Date? {
        calendar.date(byAdding: .weekOfYear, value: index, to: baseWeekStart)
    }

    static func needsRebase(collectionIndex: Int) -> Bool {
        collectionIndex < safetyMargin
            || collectionIndex >= itemCount - safetyMargin
    }

    static func rebase(
        collectionIndex: Int,
        fractionalPageOffset: Double
    ) -> VirtualWeekRebase {
        VirtualWeekRebase(
            newCollectionIndex: centerCollectionIndex,
            logicalIndexDelta: logicalIndex(forCollectionIndex: collectionIndex),
            preservedFractionalPageOffset: fractionalPageOffset
        )
    }
}
```

- [ ] **Step 4: Run the test to verify GREEN**

Compile with the new policy included, run `/tmp/VirtualWeekIndexPolicyTests`, and require exit 0.

- [ ] **Step 5: Register the source in the app target and run a macOS compile checkpoint**

Add the file reference/build phase entries, then run a clean macOS build with signing disabled. Require exit 0 before Task 2.

---

### Task 2: Conditional Fast-Flick Snap Policy

**Files:**
- Create: `Shared/Utils/ConditionalWeekSnapPolicy.swift`
- Create: `Tests/ConditionalWeekSnapPolicyTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces: `ConditionalWeekSnapMetrics`, `ConditionalWeekSnapDecision`, and `ConditionalWeekSnapPolicy.decision(metrics:)`.
- Direction convention: positive content velocity means moving toward later weeks; negative means earlier weeks.

- [ ] **Step 1: Write literal failing behavior tests**

```swift
import CoreGraphics

@main
enum ConditionalWeekSnapPolicyTests {
    static func main() {
        let width: CGFloat = 1_000

        assert(ConditionalWeekSnapPolicy.decision(metrics: .init(
            contentVelocityX: 400,
            crossAxisVelocityY: 20,
            gestureStartOffsetX: 2_000,
            proposedOffsetX: 2_480,
            weekWidth: width
        )) == .free)

        assert(ConditionalWeekSnapPolicy.decision(metrics: .init(
            contentVelocityX: 950,
            crossAxisVelocityY: 20,
            gestureStartOffsetX: 2_000,
            proposedOffsetX: 4_900,
            weekWidth: width
        )) == .snap(targetOffsetX: 3_000))

        assert(ConditionalWeekSnapPolicy.decision(metrics: .init(
            contentVelocityX: -920,
            crossAxisVelocityY: 40,
            gestureStartOffsetX: 2_000,
            proposedOffsetX: 100,
            weekWidth: width
        )) == .snap(targetOffsetX: 1_000))

        assert(ConditionalWeekSnapPolicy.decision(metrics: .init(
            contentVelocityX: 1_200,
            crossAxisVelocityY: 1_100,
            gestureStartOffsetX: 2_000,
            proposedOffsetX: 3_100,
            weekWidth: width
        )) == .free)
    }
}
```

- [ ] **Step 2: Verify RED**

Compile the test without the new production file. Expected: missing type errors.

- [ ] **Step 3: Implement the pure policy**

```swift
import CoreGraphics

struct ConditionalWeekSnapMetrics {
    var contentVelocityX: CGFloat
    var crossAxisVelocityY: CGFloat
    var gestureStartOffsetX: CGFloat
    var proposedOffsetX: CGFloat
    var weekWidth: CGFloat
}

enum ConditionalWeekSnapDecision: Equatable {
    case free
    case snap(targetOffsetX: CGFloat)
}

enum ConditionalWeekSnapPolicy {
    static let velocityThreshold: CGFloat = 0.90
    static let horizontalDominance: CGFloat = 1.15

    static func decision(
        metrics: ConditionalWeekSnapMetrics
    ) -> ConditionalWeekSnapDecision {
        guard metrics.weekWidth > 0 else { return .free }
        let horizontal = abs(metrics.contentVelocityX)
        guard horizontal / metrics.weekWidth >= velocityThreshold,
              horizontal >= abs(metrics.crossAxisVelocityY) * horizontalDominance
        else { return .free }

        let startPage = (metrics.gestureStartOffsetX / metrics.weekWidth).rounded()
        let direction: CGFloat = metrics.contentVelocityX >= 0 ? 1 : -1
        return .snap(targetOffsetX: (startPage + direction) * metrics.weekWidth)
    }
}
```

- [ ] **Step 4: Verify GREEN and register the source**

Run the standalone test and a clean macOS compile. Require both exit 0.

---

### Task 3: Snapshot Window and Retention Policy

**Files:**
- Create: `Shared/Utils/WeekSnapshotWindowPolicy.swift`
- Create: `Tests/WeekSnapshotWindowPolicyTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces: `requestedLogicalIndices(visible:)` and `retainedLogicalIndices(visible:available:)`.

- [ ] **Step 1: Write failing window tests**

```swift
import Foundation

@main
enum WeekSnapshotWindowPolicyTests {
    static func main() {
        assert(WeekSnapshotWindowPolicy.requestedLogicalIndices(
            visible: Set([4, 5])
        ) == Set(2...7))

        assert(WeekSnapshotWindowPolicy.retainedLogicalIndices(
            visible: Set([4, 5]),
            available: Set(-5...15)
        ) == Set(1...9))
    }
}
```

- [ ] **Step 2: Verify RED**

Compile without `WeekSnapshotWindowPolicy.swift`; expect missing type errors.

- [ ] **Step 3: Implement requested and retained windows**

```swift
import Foundation

enum WeekSnapshotWindowPolicy {
    static let prefetchRadius = 2
    static let retentionLimit = 9

    static func requestedLogicalIndices(visible: Set<Int>) -> Set<Int> {
        guard let lower = visible.min(), let upper = visible.max() else { return [] }
        return Set((lower - prefetchRadius)...(upper + prefetchRadius))
    }

    static func retainedLogicalIndices(
        visible: Set<Int>,
        available: Set<Int>
    ) -> Set<Int> {
        guard let lower = visible.min(), let upper = visible.max() else { return [] }
        let center = (lower + upper + 1) / 2
        let half = retentionLimit / 2
        let preferred = Set((center - half)...(center + half))
        return available.intersection(preferred).union(visible)
    }
}
```

- [ ] **Step 4: Verify GREEN and run a build checkpoint**

Run the standalone test, add the file to the app target, and require clean macOS compilation.

---

### Task 4: Immutable Week Snapshots and Batch Cache

**Files:**
- Create: `Shared/Models/WeekTimelineSnapshot.swift`
- Create: `Shared/Utils/WeekTimelineSnapshotCache.swift`
- Create: `Tests/WeekTimelineSnapshotGroupingTests.swift`
- Modify: `Views/WeekTimelineView.swift` to reuse the shared snapshot model during migration
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces immutable `WeekTimelineSnapshot`, `WeekTimelineDaySnapshot`, and `WeekTimelineItemSnapshot` values.
- Produces `@MainActor final class WeekTimelineSnapshotCache: ObservableObject` with `snapshotsByLogicalIndex`, `updateVisibleIndices(_:baseWeekStart:calendar:store:personalTasks:)`, and `invalidate()`.
- Consumes CalendarStore interval APIs exactly once per missing contiguous load interval.

- [ ] **Step 1: Write a failing grouping test around a pure grouping helper**

Test `WeekTimelineSnapshotGrouping.dayBuckets(dates:scheduled:actual:deadlines:calendar:)` with two literal days, one all-day occurrence, one timed occurrence crossing midnight, one actual session, and one deadline. Assert that the crossing occurrence is present in both intersecting day buckets and the deadline only in its due-date bucket.

- [ ] **Step 2: Verify RED**

Compile the grouping test with the existing model utilities. Expected: missing snapshot/grouping symbols.

- [ ] **Step 3: Move the existing private Week item/day/week structs into the shared snapshot file**

Preserve all fields currently consumed by `WeekColumnTimelineBlock`, deadline rows, high-importance rows, and memo footers. Add no persistence behavior to the snapshot types.

- [ ] **Step 4: Implement the pure grouping helper**

For each requested day interval, filter the already-generated interval occurrence arrays by intersection. Do not call recurrence generation from the day loop.

- [ ] **Step 5: Implement the bounded cache**

On a semantic visible-index change:

1. Ask `WeekSnapshotWindowPolicy` for requested indices.
2. Find missing indices and combine adjacent missing weeks into one date interval.
3. Call `scheduledEventOccurrencesForNormalTimeline(in:)`, `actualSessions(in:)`, and `deadlineOccurrences(in:)` once for that interval.
4. Build immutable snapshots and publish one dictionary update.
5. Evict with `retainedLogicalIndices`, never removing visible indices.

- [ ] **Step 6: Verify cache behavior**

Run the pure grouping test, policy tests, and a macOS build. Instrument the cache in a diagnostic build and confirm a horizontal drag does not call interval loaders per frame.

---

### Task 5: Extract a Single Reusable Week Page

**Files:**
- Create: `Views/WeekTimelinePage.swift`
- Modify: `Views/WeekTimelineView.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces `WeekTimelinePage(snapshot:verticalOffset:appearance:callbacks:)`.
- Produces semantic callbacks for vertical-offset changes, session/deadline selection, memo actions, and drag-to-create.
- Consumes only one immutable `WeekTimelineSnapshot`; it has no collection index or CalendarStore query access.

- [ ] **Step 1: Capture a baseline screenshot and behavior checklist from the current single focused week**

Record weekday/task header height, hour gutter alignment, session frames, deadline folding, memo footer, and default vertical position. This is the visual regression oracle for extraction.

- [ ] **Step 2: Move one-week rendering helpers out of `WeekColumnTimelineOverview`**

Move the seven-day header, grid, item positioning, overlap layout, deadline rows, memo footer, current-time indicator, and block subviews without changing constants or appearance logic.

- [ ] **Step 3: Give the page an explicit vertical-offset contract**

The page reports user-driven vertical changes and accepts programmatic offset updates tagged with a token. Ignore callbacks carrying the last applied token to prevent feedback loops.

- [ ] **Step 4: Temporarily render the extracted page through the existing Week path**

Keep existing horizontal navigation for this checkpoint only. Compare the screenshot and manually verify session taps, deadline completion, memo add/edit/delete, and drag-to-create.

- [ ] **Step 5: Build both platforms**

Require fresh macOS and generic iOS Simulator builds before adding native collections.

---

### Task 6: Shared Virtual Scroller Contract

**Files:**
- Create: `Views/VirtualWeekScroller.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces `VirtualWeekScrollerState`, `VirtualWeekScrollerRequest`, `VirtualWeekScrollerCallbacks`, and a platform-routed `VirtualWeekScroller` SwiftUI view.
- `VirtualWeekScrollerState` contains base week, dominant logical index, visible logical indices, shared vertical offset, and interaction state.
- `VirtualWeekScrollerRequest` is identifiable so Now/explicit navigation executes exactly once.

- [ ] **Step 1: Define the platform-neutral values**

Use value types with explicit equality. Do not store native views, CalendarStore, or per-frame pixel offsets in SwiftUI state.

- [ ] **Step 2: Define one page-provider closure**

The provider receives a logical index and optional cached snapshot, and returns a type-erased `AnyView` containing `WeekTimelinePage` or its lightweight loading grid.

- [ ] **Step 3: Add conditional platform routing**

Use `#if os(iOS)` and `#elseif os(macOS)` to select the adapter while keeping call sites identical.

- [ ] **Step 4: Register and compile both platforms**

At this checkpoint the adapters may render an empty diagnostic collection, but the app must compile on macOS and iOS before platform behavior is added.

---

### Task 7: iOS UICollectionView Adapter

**Files:**
- Create: `Views/VirtualWeekScroller+iOS.swift`
- Test: `Tests/ConditionalWeekSnapPolicyTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes `VirtualWeekIndexPolicy`, `ConditionalWeekSnapPolicy`, shared scroller contract, and page provider.
- Produces the iOS implementation of dominant/visible semantic callbacks and explicit navigation.

- [ ] **Step 1: Add iOS target-offset edge cases to the snap test**

Cover resizing width, fractional gesture starts, bounds clamping, and positive/negative direction. Verify RED for any missing policy normalization.

- [ ] **Step 2: Implement a fixed-width horizontal flow layout**

Use zero spacing, item width equal to collection bounds width, item height equal to collection bounds height, and invalidate on bounds-size change. Leave `isPagingEnabled` false.

- [ ] **Step 3: Override the native target-offset decision**

Capture the gesture-start content offset in `scrollViewWillBeginDragging`. In `targetContentOffset`, call `ConditionalWeekSnapPolicy`; return the native proposed offset for `.free`, and the policy offset for `.snap`.

- [ ] **Step 4: Implement reusable hosting cells**

Each cell replaces its hosting root only when its logical week or snapshot identity changes. `prepareForReuse` clears callbacks and stale content. Missing snapshots render the correct dated empty grid/loading state.

- [ ] **Step 5: Publish coalesced semantics**

Use visible index paths for `visibleLogicalIndices`. Update the dominant index only when the rounded page changes. Do not publish raw `contentOffset` through SwiftUI on every frame.

- [ ] **Step 6: Implement explicit navigation, resize preservation, and safe rebase**

Preserve `offset / oldWidth` on resize. Rebase only after dragging/deceleration ends, update the base logical offset, reload visible cells, and restore the same fractional position without animation.

- [ ] **Step 7: Run iOS build and simulator smoke verification**

Verify slow fractional rest, fast one-week snap, twelve-week travel, resize/rotation, and Now navigation.

---

### Task 8: macOS NSCollectionView Adapter

**Files:**
- Create: `Views/VirtualWeekScroller+macOS.swift`
- Test: `Tests/ConditionalWeekSnapPolicyTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes the same shared policies, contract, and provider as iOS.
- Produces precise trackpad continuous scrolling plus conditional native settling.

- [ ] **Step 1: Add recent-velocity aggregation cases**

Extend the pure policy support with `RecentHorizontalVelocity` samples. Assert a fast early movement followed by a gentle release is free, while a recent 0.90-width/second sample snaps.

- [ ] **Step 2: Implement horizontal collection and reusable NSHostingView items**

Use zero-spacing fixed-size items, a horizontally scrolling enclosing `NSScrollView`, and stable item registration. Update hosting roots only for changed logical week/snapshot identities.

- [ ] **Step 3: Capture precise scroll deltas without stealing vertical gestures**

Subclass `NSScrollView`, record timestamped horizontal/vertical deltas from the most recent short window, and pass all events to `super`. Preserve native momentum and elasticity.

- [ ] **Step 4: Apply conditional settling after live scroll**

When live/momentum scrolling ends, call the shared policy. For `.free`, do nothing. For `.snap`, animate the clip view once to the exact target and suppress duplicate end notifications until completion.

- [ ] **Step 5: Implement semantic visibility, resize preservation, Now, and safe rebase**

Match the iOS logical conventions and never publish per-frame offsets into SwiftUI state.

- [ ] **Step 6: Run macOS runtime verification and performance sampling**

Use controlled slow and fast trackpad-style input. Verify fractional rest, one-week snap, twelve-week travel, no boundary, no repeated CalendarStore queries, and no per-frame top-level state writes.

---

### Task 9: Integrate Cache, Pages, Fixed Gutter, and Existing Routes

**Files:**
- Modify: `Views/WeekTimelineView.swift`
- Modify: `Views/WeekTimelinePage.swift`
- Modify: `Shared/Utils/WeekTimelineSnapshotCache.swift`

**Interfaces:**
- Consumes all earlier tasks.
- Produces the complete Week Timeline feature on the virtual scroller.

- [ ] **Step 1: Connect visible-index changes to the cache**

On semantic visibility updates, request/prefetch snapshots. Page cells read immutable cached values. Keep the last valid snapshot during refresh.

- [ ] **Step 2: Connect the dominant week to anchor/title state**

Update `anchorDate` once when the dominant logical week changes. Compute the toolbar month title from that dominant week; fractional scrolling does not continuously mutate it.

- [ ] **Step 3: Connect shared vertical offset and fixed gutter**

The active page drives the fixed hour labels. Initialize neighboring pages to the shared offset, coalesce programmatic updates, and prevent callback loops with tokens.

- [ ] **Step 4: Restore all interaction routes**

Wire session selection, deadline detail/edit/completion, memo add/edit/delete/duplicate, drag-to-create, List toggle, quick calendar, and Now through the existing sheets and callbacks.

- [ ] **Step 5: Verify visual and functional parity**

Compare against the baseline screenshot and checklist from Task 5. Any discrepancy in header height, block geometry, gutter alignment, appearance, or task behavior must be fixed before old-code removal.

---

### Task 10: Remove the Five-Week Scroller and Obsolete Bridge

**Files:**
- Modify: `Views/WeekTimelineView.swift`
- Delete: `Views/WeekScrollOffsetBridge.swift`
- Modify: `Shared/Utils/WeekContinuousScrollPolicy.swift` only to remove now-unused scrolling/recenter APIs while retaining any still-used date helper
- Modify: `Tests/WeekContinuousScrollPolicyTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Removes `WeekScrollOffsetBridge`, `WeekScrollTargetBehavior`, five-week buffer state, pending offset adjustments, telemetry handling, and edge recentering.

- [ ] **Step 1: Prove the new path meets parity and navigation acceptance**

Do not delete the old path until both platform builds pass and runtime checks cover slow free rest, fast snap, twelve weeks each direction, Now, List, editing, and drag-to-create.

- [ ] **Step 2: Remove obsolete state and helpers**

Delete the five-week buffer/recenter code and project references. Preserve the batch interval helper only if the new cache uses it; otherwise replace its tests with the new window/cache policy tests.

- [ ] **Step 3: Compile both platforms immediately**

Require fresh macOS and iOS Simulator build exit 0. Resolve dead references without restoring the old bridge.

---

### Task 11: Final Regression, Performance, and Acceptance

**Files:**
- Test: all standalone suites under `Tests/`
- Verify: complete app targets and runtime behavior

- [ ] **Step 1: Run all new standalone policy suites**

Compile and run VirtualWeekIndex, ConditionalWeekSnap, WeekSnapshotWindow, and WeekTimelineSnapshotGrouping tests with separate `/tmp` module caches and binaries. Require every executable to exit 0.

- [ ] **Step 2: Run existing regression suites**

Run AppAppearance, CustomAppearance, LifeCategory hierarchy, TimelineBlockPresentation, SessionSurfacePresentation, TimelineInteraction, and all still-relevant Week policy tests. Require zero failures.

- [ ] **Step 3: Run fresh full builds**

Build macOS and generic iOS Simulator targets from separate new derived-data directories with signing disabled. Require exit 0 and no compile errors.

- [ ] **Step 4: Execute the runtime matrix**

On both platforms verify:

1. slow 50/50 rest remains fractional;
2. slow continuous travel exceeds twelve weeks each direction;
3. fast left/right flick snaps exactly one week;
4. mixed slow/fast gestures do not double snap;
5. vertical time stays aligned between partially visible weeks;
6. Now, List, quick calendar, editing, deadline folding/completion, memo actions, and drag-to-create work;
7. Clean and Ember styles plus every calendar background render correctly.

- [ ] **Step 5: Capture final performance evidence**

During a ten-second horizontal interaction, sample the process and confirm:

- no CalendarStore interval loader appears per frame;
- no top-level SwiftUI horizontal-offset state setter appears per frame;
- reusable page bodies are not rebuilt solely because native content offset changed;
- no sustained CPU work remains after the gesture ends.

- [ ] **Step 6: Final specification audit**

Read `docs/superpowers/specs/2026-08-31-virtual-infinite-week-scroller-design.md` line by line and map every acceptance criterion to test, build, screenshot, or performance evidence. Report any remaining platform-specific tuning issue rather than declaring completion.
