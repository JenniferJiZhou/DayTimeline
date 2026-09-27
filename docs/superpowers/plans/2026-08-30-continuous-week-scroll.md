# Continuous Week Scroll and Header Refinement Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a natural, velocity-aware continuous Week Timeline with a rolling five-week buffer, exact shared header color, larger weekday/date labels, and deadline folding controls that appear only above three incomplete tasks.

**Architecture:** Keep `WeekTimelineView` as the feature owner, but move deterministic date-window, settling, offset-compensation, and deadline-row decisions into testable policies. Render five week groups in the existing single horizontal timeline so headers, tasks, sessions, and footer share one offset; use a narrow platform scroll-offset bridge only to observe and compensate native scroll position. Resolve one opaque header surface token from the selected calendar background and apply it to both header bands.

**Tech Stack:** Swift 5, SwiftUI, SwiftData, Foundation, CoreGraphics, AppKit on macOS, UIKit on iOS, standalone Swift policy tests, Xcode 17 toolchain; deployment targets remain iOS 17 and macOS 14.

**Spec:** `docs/superpowers/specs/2026-08-30-continuous-week-scroll-design.md`

## Global Constraints

- Week Timeline alone receives continuous horizontal navigation; Week List remains vertical.
- Slow movement below 75% of a week and below 0.9 week widths/second may rest between weeks.
- Movement reaching 75% of a week or 0.9 week widths/second settles to exactly one adjacent week.
- Horizontal intent must exceed vertical magnitude by at least 15%.
- Left reveals the next week; right reveals the previous week.
- Completed deadlines remain persisted and are hidden from Week views.
- The rolling buffer contains exactly five Monday-based weeks centered on its buffer center.
- Do not introduce third-party dependencies.
- The project directory is not a Git repository. Replace commit steps with explicit verification checkpoints; do not initialize Git as part of this plan.

---

## File Structure

- Create `Shared/Utils/WeekContinuousScrollPolicy.swift`: pure rolling-window, focus, settling, and offset-compensation decisions.
- Create `Tests/WeekContinuousScrollPolicyTests.swift`: deterministic policy tests with literal dates and geometry values.
- Modify `Shared/Models/CustomAppearance.swift`: deterministic opaque calendar-header surface style.
- Create `Views/CalendarHeaderSurface.swift`: one reusable SwiftUI modifier that maps the surface style to a platform color.
- Modify `Tests/CustomAppearanceTests.swift`: light, dark, and system header surface coverage.
- Modify `Shared/Utils/TimelineLayout.swift`: deadline folding visibility and row-count policy.
- Modify `Tests/TimelineInteractionPolicyTests.swift`: 0/1/3/4+ incomplete deadline behavior.
- Create `Views/WeekScrollOffsetBridge.swift`: platform bridge plus custom SwiftUI scroll-target behavior.
- Modify `Views/WeekTimelineView.swift`: remove arrows, increase typography, use five-week data, render continuous groups, pin the gutter, and apply task/header policies.
- Modify `DayTimeline.xcodeproj/project.pbxproj`: add the three new production Swift files to the DayTimeline target.

---

### Task 1: Rolling Window and Gesture Decision Policies

**Files:**
- Create: `Shared/Utils/WeekContinuousScrollPolicy.swift`
- Create: `Tests/WeekContinuousScrollPolicyTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `MondayFirstWeekPolicy.weekStart(containing:calendar:)` from `Shared/Utils/TimelineLayout.swift`.
- Produces: `WeekScrollSettleDecision`, `WeekScrollMetrics`, and `WeekContinuousScrollPolicy` for Tasks 4 and 5.

- [ ] **Step 1: Write the failing rolling-window tests**

Create `Tests/WeekContinuousScrollPolicyTests.swift` with literal UTC dates:

```swift
import CoreGraphics
import Foundation

@main
enum WeekContinuousScrollPolicyTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let focused = date(2026, 8, 26, calendar: calendar)

        assert(
            WeekContinuousScrollPolicy.bufferedWeekStarts(
                centeredOn: focused,
                calendar: calendar
            ) == [
                date(2026, 8, 10, calendar: calendar),
                date(2026, 8, 17, calendar: calendar),
                date(2026, 8, 24, calendar: calendar),
                date(2026, 8, 31, calendar: calendar),
                date(2026, 9, 7, calendar: calendar),
            ]
        )

        assert(WeekContinuousScrollPolicy.focusedWeekIndex(
            contentOffsetX: 200,
            weekWidth: 100,
            weekCount: 5
        ) == 2)
        assert(WeekContinuousScrollPolicy.focusedWeekIndex(
            contentOffsetX: 352,
            weekWidth: 100,
            weekCount: 5
        ) == 4)
        assert(WeekContinuousScrollPolicy.focusedWeekIndex(
            contentOffsetX: -30,
            weekWidth: 100,
            weekCount: 5
        ) == 0)

        assert(WeekContinuousScrollPolicy.compensatedOffset(
            currentOffsetX: 400,
            oldFocusedIndex: 4,
            newFocusedIndex: 2,
            weekWidth: 100
        ) == 200)
        assert(WeekContinuousScrollPolicy.compensatedOffset(
            currentOffsetX: 0,
            oldFocusedIndex: 0,
            newFocusedIndex: 2,
            weekWidth: 100
        ) == 200)
    }

    private static func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
}
```

- [ ] **Step 2: Run the test and verify RED**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineWeekScrollPolicyRedCache \
xcrun swiftc Shared/Utils/TimelineLayout.swift \
Tests/WeekContinuousScrollPolicyTests.swift \
-o /tmp/WeekContinuousScrollPolicyTests
```

Expected: compilation fails because the `WeekContinuousScrollPolicy` types do not exist yet.

- [ ] **Step 3: Add failing gesture-settling cases**

Append before the closing `main()` brace:

```swift
let weekWidth: CGFloat = 1_000

assert(WeekContinuousScrollPolicy.settleDecision(
    metrics: .init(
        contentTravelX: 500,
        crossAxisTravelY: 20,
        contentVelocityX: 400,
        crossAxisVelocityY: 20,
        weekWidth: weekWidth
    )
) == .free)

assert(WeekContinuousScrollPolicy.settleDecision(
    metrics: .init(
        contentTravelX: 760,
        crossAxisTravelY: 20,
        contentVelocityX: 200,
        crossAxisVelocityY: 20,
        weekWidth: weekWidth
    )
) == .adjacent(1))

assert(WeekContinuousScrollPolicy.settleDecision(
    metrics: .init(
        contentTravelX: -180,
        crossAxisTravelY: 10,
        contentVelocityX: -950,
        crossAxisVelocityY: 40,
        weekWidth: weekWidth
    )
) == .adjacent(-1))

assert(WeekContinuousScrollPolicy.settleDecision(
    metrics: .init(
        contentTravelX: 820,
        crossAxisTravelY: 760,
        contentVelocityX: 100,
        crossAxisVelocityY: 100,
        weekWidth: weekWidth
    )
) == .free)

assert(WeekContinuousScrollPolicy.settleDecision(
    metrics: .init(
        contentTravelX: 2_400,
        crossAxisTravelY: 0,
        contentVelocityX: 2_000,
        crossAxisVelocityY: 0,
        weekWidth: weekWidth
    )
) == .adjacent(1))
```

These catch wrong distance thresholds, wrong direction, vertical gesture theft, and multiweek skipping.

- [ ] **Step 4: Implement the minimal pure policy**

Create `Shared/Utils/WeekContinuousScrollPolicy.swift`:

```swift
import CoreGraphics
import Foundation

enum WeekScrollSettleDecision: Equatable {
    case free
    case adjacent(Int)
}

struct WeekScrollMetrics {
    var contentTravelX: CGFloat
    var crossAxisTravelY: CGFloat
    var contentVelocityX: CGFloat
    var crossAxisVelocityY: CGFloat
    var weekWidth: CGFloat
}

enum WeekContinuousScrollPolicy {
    static let bufferedWeekOffsets = [-2, -1, 0, 1, 2]
    static let distanceThreshold: CGFloat = 0.75
    static let velocityThreshold: CGFloat = 0.9
    static let horizontalDominance: CGFloat = 1.15

    static func bufferedWeekStarts(
        centeredOn date: Date,
        calendar: Calendar
    ) -> [Date] {
        let center = MondayFirstWeekPolicy.weekStart(
            containing: date,
            calendar: calendar
        )
        return bufferedWeekOffsets.compactMap {
            calendar.date(byAdding: .weekOfYear, value: $0, to: center)
        }
    }

    static func focusedWeekIndex(
        contentOffsetX: CGFloat,
        weekWidth: CGFloat,
        weekCount: Int
    ) -> Int {
        guard weekWidth > 0, weekCount > 0 else { return 0 }
        let rawIndex = Int((contentOffsetX / weekWidth).rounded())
        return min(max(rawIndex, 0), weekCount - 1)
    }

    static func compensatedOffset(
        currentOffsetX: CGFloat,
        oldFocusedIndex: Int,
        newFocusedIndex: Int,
        weekWidth: CGFloat
    ) -> CGFloat {
        currentOffsetX + CGFloat(newFocusedIndex - oldFocusedIndex) * weekWidth
    }

    static func settleDecision(
        metrics: WeekScrollMetrics
    ) -> WeekScrollSettleDecision {
        guard metrics.weekWidth > 0 else { return .free }

        let horizontalMagnitude = max(
            abs(metrics.contentTravelX) / metrics.weekWidth,
            abs(metrics.contentVelocityX) / metrics.weekWidth
        )
        let verticalMagnitude = max(
            abs(metrics.crossAxisTravelY) / metrics.weekWidth,
            abs(metrics.crossAxisVelocityY) / metrics.weekWidth
        )
        guard horizontalMagnitude >= verticalMagnitude * horizontalDominance else {
            return .free
        }

        let distanceRatio = abs(metrics.contentTravelX) / metrics.weekWidth
        let velocityRatio = abs(metrics.contentVelocityX) / metrics.weekWidth
        guard distanceRatio >= distanceThreshold || velocityRatio >= velocityThreshold else {
            return .free
        }

        let signedSource = velocityRatio >= velocityThreshold
            ? metrics.contentVelocityX
            : metrics.contentTravelX
        return .adjacent(signedSource >= 0 ? 1 : -1)
    }
}
```

- [ ] **Step 5: Run GREEN verification**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineWeekScrollPolicyGreenCache \
xcrun swiftc Shared/Utils/TimelineLayout.swift \
Shared/Utils/WeekContinuousScrollPolicy.swift \
Tests/WeekContinuousScrollPolicyTests.swift \
-o /tmp/WeekContinuousScrollPolicyTests
```

Then:

```bash
/tmp/WeekContinuousScrollPolicyTests
```

Expected: exit status 0 with no output.

- [ ] **Step 6: Add the file to the application target**

Modify `DayTimeline.xcodeproj/project.pbxproj` with one unique `PBXFileReference`, one `PBXBuildFile`, add the file reference under the Shared/Utils group, and add the build file under DayTimeline Sources. Use IDs that do not appear elsewhere, for example:

```text
WCS000000000000000000001 /* WeekContinuousScrollPolicy.swift in Sources */
WCS000000000000000000002 /* WeekContinuousScrollPolicy.swift */
```

- [ ] **Step 7: Verification checkpoint**

Record that the policy test exits 0 and `rg -n "WeekContinuousScrollPolicy.swift" DayTimeline.xcodeproj/project.pbxproj` returns all three expected project references. No Git commit is attempted.

---

### Task 2: Exact Shared Header Surface

**Files:**
- Modify: `Shared/Models/CustomAppearance.swift`
- Create: `Views/CalendarHeaderSurface.swift`
- Modify: `Tests/CustomAppearanceTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `AppBackgroundChoice`, `RGBColor`, and `CustomAppearancePreferences.backgroundChoiceKey`.
- Produces: `CalendarHeaderSurfaceStyle`, `AppBackgroundChoice.calendarHeaderSurfaceStyle`, and `View.calendarHeaderSurface()` for Task 5.

- [ ] **Step 1: Write failing surface-policy tests**

Append to `Tests/CustomAppearanceTests.swift`:

```swift
assert(AppBackgroundChoice.system.calendarHeaderSurfaceStyle == .systemSecondary)

guard case let .solid(maroonSurface) = AppBackgroundChoice.maroon.calendarHeaderSurfaceStyle else {
    assertionFailure("Maroon must resolve to an opaque solid header surface")
    return
}
assert(abs(maroonSurface.red - 0.3011764706) < 0.000001)
assert(abs(maroonSurface.green - 0.1) < 0.000001)
assert(abs(maroonSurface.blue - 0.1247058824) < 0.000001)

guard case let .solid(boneSurface) = AppBackgroundChoice.boneWhite.calendarHeaderSurfaceStyle else {
    assertionFailure("Bone White must resolve to an opaque solid header surface")
    return
}
assert(abs(boneSurface.red - 0.7888627451) < 0.000001)
assert(abs(boneSurface.green - 0.7704313725) < 0.000001)
assert(abs(boneSurface.blue - 0.7077647059) < 0.000001)
```

These literal values represent 10% white over dark Maroon and 6% black over light Bone White.

- [ ] **Step 2: Run RED verification**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineHeaderSurfaceRedCache \
xcrun swiftc Shared/Models/CustomAppearance.swift \
Tests/CustomAppearanceTests.swift \
-o /tmp/CustomAppearanceTests
```

Expected: compilation fails because `CalendarHeaderSurfaceStyle` and `calendarHeaderSurfaceStyle` do not exist.

- [ ] **Step 3: Implement deterministic surface resolution**

Add beside `AppBackgroundChoice` in `Shared/Models/CustomAppearance.swift`:

```swift
enum CalendarHeaderSurfaceStyle: Equatable {
    case systemSecondary
    case solid(RGBColor)
}
```

Add this property inside `AppBackgroundChoice`:

```swift
var calendarHeaderSurfaceStyle: CalendarHeaderSurfaceStyle {
    guard let rgb else {
        return .systemSecondary
    }

    if calendarColorScheme == .light {
        return .solid(
            RGBColor(red: 0, green: 0, blue: 0)
                .composited(over: rgb, opacity: 0.06)
        )
    }

    return .solid(
        RGBColor(red: 1, green: 1, blue: 1)
            .composited(over: rgb, opacity: 0.10)
    )
}
```

- [ ] **Step 4: Run GREEN policy verification**

Compile and run `CustomAppearanceTests` with the Step 2 command, followed by:

```bash
/tmp/CustomAppearanceTests
```

Expected: exit status 0.

- [ ] **Step 5: Add one reusable SwiftUI surface modifier**

Create `Views/CalendarHeaderSurface.swift`:

```swift
import SwiftUI

private struct CalendarHeaderSurfaceModifier: ViewModifier {
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue

    @ViewBuilder
    func body(content: Content) -> some View {
        let choice = AppBackgroundChoice.resolved(rawValue: backgroundChoiceRawValue)
        switch choice.calendarHeaderSurfaceStyle {
        case .systemSecondary:
            #if os(macOS)
            content.background(Color(nsColor: .controlBackgroundColor))
            #else
            content.background(Color(uiColor: .secondarySystemBackground))
            #endif
        case let .solid(rgb):
            content.background(rgb.color)
        }
    }
}

extension View {
    func calendarHeaderSurface() -> some View {
        modifier(CalendarHeaderSurfaceModifier())
    }
}
```

- [ ] **Step 6: Add the modifier file to the app target and parse it**

Add `CalendarHeaderSurface.swift` to the Views group and DayTimeline Sources in the Xcode project with unique IDs. Then run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineHeaderSurfaceParseCache \
xcrun swiftc -frontend -parse \
Shared/Models/CustomAppearance.swift \
Views/CalendarHeaderSurface.swift
```

Expected: exit status 0.

- [ ] **Step 7: Verification checkpoint**

Record the passing appearance test, successful parse, and project-file references. Do not initialize or commit a Git repository.

---

### Task 3: Deadline Folding Only Above Three Tasks

**Files:**
- Modify: `Shared/Utils/TimelineLayout.swift`
- Modify: `Tests/TimelineInteractionPolicyTests.swift`
- Modify: `Views/WeekTimelineView.swift`

**Interfaces:**
- Consumes: deadline completion-state arrays and per-day collapsed state.
- Produces: `WeekDeadlineHeaderPresentation`, `WeekDeadlineHeaderLayoutPolicy.presentation(completionStates:isCollapsed:)`.

- [ ] **Step 1: Replace old row-count assertions with failing boundary tests**

In `Tests/TimelineInteractionPolicyTests.swift`, replace the current `WeekDeadlineHeaderLayoutPolicy` assertions with:

```swift
assert(
    WeekDeadlineHeaderLayoutPolicy.presentation(
        completionStates: [],
        isCollapsed: false
    ) == .init(visibleIncompleteCount: 0, showsChevron: false)
)
assert(
    WeekDeadlineHeaderLayoutPolicy.presentation(
        completionStates: [false, true, false],
        isCollapsed: false
    ) == .init(visibleIncompleteCount: 2, showsChevron: false)
)
assert(
    WeekDeadlineHeaderLayoutPolicy.presentation(
        completionStates: [false, false, false],
        isCollapsed: true
    ) == .init(visibleIncompleteCount: 3, showsChevron: false)
)
assert(
    WeekDeadlineHeaderLayoutPolicy.presentation(
        completionStates: [false, false, false, false, true],
        isCollapsed: false
    ) == .init(visibleIncompleteCount: 4, showsChevron: true)
)
assert(
    WeekDeadlineHeaderLayoutPolicy.presentation(
        completionStates: [false, false, false, false, true],
        isCollapsed: true
    ) == .init(visibleIncompleteCount: 3, showsChevron: true)
)
```

- [ ] **Step 2: Run RED verification**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineDeadlineFoldRedCache \
xcrun swiftc Shared/Utils/TimelineLayout.swift \
Tests/TimelineInteractionPolicyTests.swift \
-o /tmp/TimelineInteractionPolicyTests
```

Expected: compilation fails because `presentation` and `WeekDeadlineHeaderPresentation` do not exist.

- [ ] **Step 3: Implement the presentation policy**

Replace `WeekDeadlineHeaderLayoutPolicy` in `Shared/Utils/TimelineLayout.swift` with:

```swift
struct WeekDeadlineHeaderPresentation: Equatable {
    var visibleIncompleteCount: Int
    var showsChevron: Bool

    var visibleRowCount: Int {
        visibleIncompleteCount + (showsChevron ? 1 : 0)
    }
}

enum WeekDeadlineHeaderLayoutPolicy {
    static let collapsedLimit = 3

    static func presentation(
        completionStates: [Bool],
        isCollapsed: Bool
    ) -> WeekDeadlineHeaderPresentation {
        let incompleteCount = completionStates.filter { !$0 }.count
        let showsChevron = incompleteCount > collapsedLimit
        let visibleCount = showsChevron && isCollapsed
            ? collapsedLimit
            : incompleteCount
        return WeekDeadlineHeaderPresentation(
            visibleIncompleteCount: visibleCount,
            showsChevron: showsChevron
        )
    }
}
```

- [ ] **Step 4: Run GREEN policy verification**

Compile and run the test from Step 2. Expected: exit status 0.

- [ ] **Step 5: Make Week Timeline rendering consume the policy**

In `WeekColumnTimelineOverview`, replace unconditional all-task rendering and unconditional chevron rendering with one computed presentation per day:

```swift
private func deadlinePresentation(for day: WeekTimelineDay) -> WeekDeadlineHeaderPresentation {
    WeekDeadlineHeaderLayoutPolicy.presentation(
        completionStates: day.deadlines.map(\.isCompleted),
        isCollapsed: collapsedDueDays.contains(normalizedDayKey(for: day.date))
    )
}
```

Inside `deadlineHeaderRows(for:)`, derive and slice incomplete deadlines:

```swift
let presentation = deadlinePresentation(for: day)
let incompleteDeadlines = day.deadlines.filter { !$0.isCompleted }
let visibleDeadlines = Array(
    incompleteDeadlines.prefix(presentation.visibleIncompleteCount)
)
```

Pass `visibleDeadlines` to `CompactDeadlineListView`. Render the chevron button only inside:

```swift
if presentation.showsChevron {
    deadlineCollapseButton(for: day.date)
}
```

Return `deadlinePresentation(for: day).visibleRowCount` from `deadlineDisplayRowCount(for:)`. The existing `collapsedDueDays` set remains the only folding state.

- [ ] **Step 6: Parse and rebuild the focused files**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineDeadlineFoldParseCache \
xcrun swiftc -frontend -parse \
Shared/Utils/TimelineLayout.swift \
Views/WeekTimelineView.swift
```

Expected: exit status 0. Re-run `TimelineInteractionPolicyTests`; expected exit status 0.

- [ ] **Step 7: Verification checkpoint**

Record passing policy tests and confirm manually from the source call sites that 0–3 incomplete rows do not build a chevron, while 4+ rows do.

---

### Task 4: Native Scroll Telemetry, Compensation, and Target Behavior

**Files:**
- Create: `Views/WeekScrollOffsetBridge.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`
- Test: `Tests/WeekContinuousScrollPolicyTests.swift`

**Interfaces:**
- Consumes: `WeekContinuousScrollPolicy.settleDecision(metrics:)` and `WeekScrollOffsetAdjustment` requests from Task 5.
- Produces: `WeekScrollOffsetAdjustment`, `WeekScrollTelemetry`, `WeekScrollOffsetBridge`, and `WeekScrollTargetBehavior`.

- [ ] **Step 1: Add failing compensation-token and alignment tests**

Append to `Tests/WeekContinuousScrollPolicyTests.swift`:

```swift
assert(WeekContinuousScrollPolicy.isWeekAligned(
    contentOffsetX: 200,
    weekWidth: 100,
    toleranceRatio: 0.02
))
assert(!WeekContinuousScrollPolicy.isWeekAligned(
    contentOffsetX: 248,
    weekWidth: 100,
    toleranceRatio: 0.02
))
assert(WeekContinuousScrollPolicy.recenteredIndex(
    focusedIndex: 0,
    weekCount: 5
) == 2)
assert(WeekContinuousScrollPolicy.recenteredIndex(
    focusedIndex: 4,
    weekCount: 5
) == 2)
assert(WeekContinuousScrollPolicy.recenteredIndex(
    focusedIndex: 2,
    weekCount: 5
) == nil)
```

- [ ] **Step 2: Verify RED, then add the minimal helpers**

Run Task 1's test command. Expected: compilation fails for the missing helpers. Add to `WeekContinuousScrollPolicy`:

```swift
static func isWeekAligned(
    contentOffsetX: CGFloat,
    weekWidth: CGFloat,
    toleranceRatio: CGFloat = 0.02
) -> Bool {
    guard weekWidth > 0 else { return false }
    let nearest = (contentOffsetX / weekWidth).rounded() * weekWidth
    return abs(contentOffsetX - nearest) <= weekWidth * toleranceRatio
}

static func recenteredIndex(
    focusedIndex: Int,
    weekCount: Int
) -> Int? {
    guard weekCount == bufferedWeekOffsets.count,
          focusedIndex == 0 || focusedIndex == weekCount - 1 else {
        return nil
    }
    return weekCount / 2
}
```

Re-run the policy test. Expected: exit status 0.

- [ ] **Step 3: Create shared bridge data types and target behavior**

Create `Views/WeekScrollOffsetBridge.swift` beginning with:

```swift
import SwiftUI

struct WeekScrollOffsetAdjustment: Equatable, Identifiable {
    let id = UUID()
    var deltaX: CGFloat

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.deltaX == rhs.deltaX
    }
}

struct WeekScrollTelemetry: Equatable {
    var contentOffsetX: CGFloat = 0
    var isInteracting = false
}

struct WeekScrollTargetBehavior: ScrollTargetBehavior {
    var weekWidth: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let travel = target.rect.minX - context.originalTarget.rect.minX
        let contentVelocityX = travel == 0
            ? context.velocity.dx
            : (travel < 0 ? -abs(context.velocity.dx) : abs(context.velocity.dx))
        let decision = WeekContinuousScrollPolicy.settleDecision(
            metrics: WeekScrollMetrics(
                contentTravelX: travel,
                crossAxisTravelY: 0,
                contentVelocityX: contentVelocityX,
                crossAxisVelocityY: context.velocity.dy,
                weekWidth: weekWidth
            )
        )
        guard case let .adjacent(offset) = decision else { return }
        target.rect.origin.x = context.originalTarget.rect.minX
            + CGFloat(offset) * weekWidth
    }
}
```

- [ ] **Step 4: Implement the macOS offset observer**

Under `#if os(macOS)`, add an `NSViewRepresentable` whose coordinator:

```swift
final class Coordinator {
    weak var scrollView: NSScrollView?
    var boundsObserver: NSObjectProtocol?
    var onTelemetry: (WeekScrollTelemetry) -> Void
    var appliedAdjustmentID: UUID?

    func attach(from probe: NSView) {
        var candidate: NSView? = probe
        while let view = candidate {
            if let enclosing = view.enclosingScrollView,
               enclosing.hasHorizontalScroller {
                attach(to: enclosing)
                return
            }
            candidate = view.superview
        }
    }

    func apply(_ adjustment: WeekScrollOffsetAdjustment?) {
        guard let adjustment,
              adjustment.id != appliedAdjustmentID,
              let scrollView else { return }
        appliedAdjustmentID = adjustment.id
        let current = scrollView.contentView.bounds.origin
        scrollView.contentView.scroll(
            to: NSPoint(x: current.x + adjustment.deltaX, y: current.y)
        )
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
}
```

`attach(to:)` must set `postsBoundsChangedNotifications = true`, observe `NSView.boundsDidChangeNotification`, and report `contentView.bounds.origin.x`. Use `NSScrollView.willStartLiveScrollNotification` and `didEndLiveScrollNotification` to update `isInteracting`. Remove all observers in `dismantleNSView`.

- [ ] **Step 5: Implement the iOS offset observer**

Under `#elseif os(iOS)`, add a `UIViewRepresentable` probe. Traverse superviews until finding a `UIScrollView` whose `contentSize.width > bounds.width` or `alwaysBounceHorizontal` is true. Observe `contentOffset` with `NSKeyValueObservation`, report `isDragging || isDecelerating`, and apply each adjustment once with:

```swift
scrollView.setContentOffset(
    CGPoint(
        x: scrollView.contentOffset.x + adjustment.deltaX,
        y: scrollView.contentOffset.y
    ),
    animated: false
)
```

Invalidate the observation in dismantling/deinitialization.

- [ ] **Step 6: Expose one cross-platform SwiftUI entry point**

The public bridge signature must be identical on both platforms:

```swift
struct WeekScrollOffsetBridge: View {
    var adjustment: WeekScrollOffsetAdjustment?
    var onTelemetry: (WeekScrollTelemetry) -> Void

    var body: some View {
        PlatformWeekScrollProbe(
            adjustment: adjustment,
            onTelemetry: onTelemetry
        )
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
    }
}
```

- [ ] **Step 7: Add the bridge file to the app target and compile**

Add one file reference and build file in the Xcode project. Run a full macOS build:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineWeekBridgeBuildCache \
xcodebuild -quiet \
-project DayTimeline.xcodeproj \
-scheme DayTimeline \
-configuration Debug \
-destination 'platform=macOS' \
-derivedDataPath /tmp/DayTimelineWeekBridgeBuild \
CODE_SIGNING_ALLOWED=NO build
```

Expected: exit status 0. If Xcode's internal sandbox blocks compilation, rerun the identical command with approved unsandboxed execution; do not change source code to work around the environment.

- [ ] **Step 8: Verification checkpoint**

Record the passing policy test, macOS build, and presence of the bridge file in the DayTimeline Sources phase.

---

### Task 5: Integrate the Five-Week Continuous Timeline

**Files:**
- Modify: `Views/WeekTimelineView.swift`
- Test: `Tests/WeekContinuousScrollPolicyTests.swift`

**Interfaces:**
- Consumes: all Task 1 policies, `WeekScrollOffsetBridge`, `WeekScrollTargetBehavior`, `View.calendarHeaderSurface()`, and the Task 3 deadline presentation.
- Produces: the complete user-visible continuous Week Timeline.

- [ ] **Step 1: Separate focused-week and buffered-week state**

Add state to `WeekTimelineView`:

```swift
@State private var bufferCenterWeekStart: Date?
@State private var weekHorizontalCenterRequest = 0
```

Add a stable week-group identity and replace the single `weekDates` concept with these exact computed properties:

```swift
private struct WeekTimelineBufferWeek: Identifiable {
    var start: Date
    var days: [WeekTimelineDay]

    var id: Date { start }
}

private var focusedWeekStart: Date {
    MondayFirstWeekPolicy.weekStart(
        containing: anchorDate,
        calendar: calendar
    )
}

private var focusedWeekDates: [Date] {
    dates(inWeekStarting: focusedWeekStart)
}

private var bufferedWeekStarts: [Date] {
    WeekContinuousScrollPolicy.bufferedWeekStarts(
        centeredOn: bufferCenterWeekStart ?? focusedWeekStart,
        calendar: calendar
    )
}

private var bufferedWeeks: [WeekTimelineBufferWeek] {
    bufferedWeekStarts.map { start in
        WeekTimelineBufferWeek(
            start: start,
            days: dates(inWeekStarting: start).map(makeWeekTimelineDay)
        )
    }
}

private func dates(inWeekStarting start: Date) -> [Date] {
    (0..<7).compactMap {
        calendar.date(byAdding: .day, value: $0, to: start)
            .map { calendar.startOfDay(for: $0) }
    }
}
```

Extract the current `WeekTimelineDay` initializer into `makeWeekTimelineDay(_:)`. Use `focusedWeekDates` in List mode and `bufferedWeeks` in Timeline mode.

- [ ] **Step 2: Remove navigation arrows and use the focused month title**

Delete both previous/next `Button` blocks and remove `moveWeek(by:)` if no call sites remain. Keep this toolbar order:

```swift
Picker(...)
Text(weekRangeTitle)
Button(action: onShowQuickCalendar) { ... }
Spacer()
Button(displayModeToggleTitle) { ... }
Button("Now") { ... }
```

Calculate `weekRangeTitle` from `focusedWeekStart`. Replace `.background(.thinMaterial)` on the toolbar with `.calendarHeaderSurface()`.

- [ ] **Step 3: Increase weekday/date typography and share the exact surface**

In `stickyDayHeader`, use:

```swift
Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
    .font(.title3.weight(.semibold))

Text(DateFormatting.dayNumberTitle(day.date, calendar: calendar))
    .font(.body.weight(.medium))
    .foregroundStyle(.secondary)
```

Set `dayTitleHeaderHeight` to `38`. Replace the `stickyWeekHeader` material background with `.calendarHeaderSurface()` and ensure individual day columns do not add any material or translucent fill.

- [ ] **Step 4: Change the overview input from one week to five**

Change the overview interface to:

```swift
private struct WeekColumnTimelineOverview: View {
    var weeks: [WeekTimelineBufferWeek]
    var calendar: Calendar
    @Binding var focusedWeekStart: Date
    @Binding var bufferCenterWeekStart: Date?
    var centerRequest: Int
    // retain existing callbacks and vertical scrollRequest
}
```

Pass a focused-week binding that writes a normalized Monday into `anchorDate`:

```swift
focusedWeekStart: Binding(
    get: { focusedWeekStart },
    set: { anchorDate = $0 }
)
```

- [ ] **Step 5: Render five exact-width week groups**

In the overview `GeometryReader`, calculate:

```swift
let weekWidth = max(geometry.size.width - hourLabelWidth, 1)
let dayColumnWidth = max(minimumColumnWidth, weekWidth / 7)
let renderedWeekWidth = dayColumnWidth * 7
```

Replace flat day loops with week groups:

```swift
HStack(alignment: .top, spacing: 0) {
    ForEach(weeks) { week in
        HStack(alignment: .top, spacing: 0) {
            ForEach(week.days) { day in
                stickyDayHeader(day, width: dayColumnWidth)
            }
        }
        .frame(width: renderedWeekWidth, alignment: .leading)
        .id(week.start)
    }
}
```

Apply the same grouping and width to the timeline body and memo footer. The three regions remain inside the existing single outer horizontal `ScrollView`; do not create separate horizontal scroll views.

Add `private var allDays: [WeekTimelineDay] { weeks.flatMap(\.days) }` inside the overview. Replace every max-deadline-row, deadline-header-height, and footer-height calculation that previously read `days` with `allDays`; only the rendering loops read `week.days`.

- [ ] **Step 6: Pin the hour gutter using telemetry counter-offset**

Add overview state:

```swift
@State private var scrollTelemetry = WeekScrollTelemetry()
@State private var pendingOffsetAdjustment: WeekScrollOffsetAdjustment?
@State private var hasPositionedInitialWeek = false
```

Attach the bridge inside the horizontal scroll content:

```swift
.background {
    WeekScrollOffsetBridge(
        adjustment: pendingOffsetAdjustment,
        onTelemetry: {
            handleScrollTelemetry(
                $0,
                renderedWeekWidth: renderedWeekWidth
            )
        }
    )
}
```

Apply `.offset(x: scrollTelemetry.contentOffsetX)` and a high `zIndex` to the corner gutter, `hourLabelColumn`, and footer gutter. Give each gutter an opaque background: header/footer use `.calendarHeaderSurface()` and the hour gutter uses the resolved calendar canvas background so horizontally moving day content cannot show through.

- [ ] **Step 7: Observe focus and recenter only at aligned buffer edges**

Implement:

```swift
private func handleScrollTelemetry(
    _ telemetry: WeekScrollTelemetry,
    renderedWeekWidth: CGFloat
) {
    scrollTelemetry = telemetry
    guard renderedWeekWidth > 0 else { return }

    let index = WeekContinuousScrollPolicy.focusedWeekIndex(
        contentOffsetX: telemetry.contentOffsetX,
        weekWidth: renderedWeekWidth,
        weekCount: weeks.count
    )
    guard weeks.indices.contains(index) else {
        return
    }
    let candidate = weeks[index].start
    if !calendar.isDate(candidate, inSameDayAs: focusedWeekStart) {
        focusedWeekStart = candidate
    }

    guard !telemetry.isInteracting,
          WeekContinuousScrollPolicy.isWeekAligned(
              contentOffsetX: telemetry.contentOffsetX,
              weekWidth: renderedWeekWidth
          ),
          let newIndex = WeekContinuousScrollPolicy.recenteredIndex(
              focusedIndex: index,
              weekCount: weeks.count
          ) else {
        return
    }

    let compensated = WeekContinuousScrollPolicy.compensatedOffset(
        currentOffsetX: telemetry.contentOffsetX,
        oldFocusedIndex: index,
        newFocusedIndex: newIndex,
        weekWidth: renderedWeekWidth
    )
    bufferCenterWeekStart = candidate
    DispatchQueue.main.async {
        pendingOffsetAdjustment = WeekScrollOffsetAdjustment(
            deltaX: compensated - telemetry.contentOffsetX
        )
    }
}
```

The next-main-loop adjustment is intentional: it lets SwiftUI replace the five buffered groups before the native offset correction runs. Guard recentering with the adjustment UUID and an `isRecentering` flag cleared after the next telemetry update, so one settled event cannot apply the shift twice.

- [ ] **Step 8: Attach native settling and initial positioning**

Apply:

```swift
.scrollTargetBehavior(
    WeekScrollTargetBehavior(weekWidth: renderedWeekWidth)
)
```

Wrap the overview's horizontal scroll view in `ScrollViewReader`. On first valid layout, set `bufferCenterWeekStart` to the normalized focused week, then position it without animation:

```swift
proxy.scrollTo(focusedWeekStart, anchor: .trailing)
hasPositionedInitialWeek = true
```

The `.trailing` anchor is required: a week width equals viewport width minus the fixed gutter, so trailing alignment places Monday immediately after the gutter.

- [ ] **Step 9: Preserve Now, resizing, and external anchor updates**

The scroll proxy lives inside `WeekColumnTimelineOverview`, so parent controls request a center operation with `centerRequest`. In the parent Now action, calculate the Monday before mutating state:

```swift
let now = Date()
let todayWeekStart = MondayFirstWeekPolicy.weekStart(
    containing: now,
    calendar: calendar
)
anchorDate = now
bufferCenterWeekStart = todayWeekStart
weekHorizontalCenterRequest += 1
weekTimelineScrollRequest += 1
```

Pass `centerRequest: weekHorizontalCenterRequest` into the overview. Inside the overview, observe `.onChange(of: centerRequest)` and scroll to the bound `focusedWeekStart` with:

```swift
withAnimation(.snappy(duration: 0.32, extraBounce: 0.05)) {
    proxy.scrollTo(focusedWeekStart, anchor: .trailing)
}
```

Retain `weekTimelineScrollRequest` for vertical current-time positioning. On width changes, preserve the focused week and realign it with `.trailing`; do not reset to today's week. If a future quick-calendar action keeps Week mode while changing `anchorDate`, it must also increment `weekHorizontalCenterRequest`; the current quick-calendar route switches to Day mode and needs no extra Week request.

- [ ] **Step 10: Parse, test, and build**

Run both standalone suites:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineWeekIntegrationPolicyCache \
xcrun swiftc Shared/Utils/TimelineLayout.swift \
Shared/Utils/WeekContinuousScrollPolicy.swift \
Tests/WeekContinuousScrollPolicyTests.swift \
-o /tmp/WeekContinuousScrollPolicyTests
```

```bash
/tmp/WeekContinuousScrollPolicyTests
```

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineWeekIntegrationLayoutCache \
xcrun swiftc Shared/Utils/TimelineLayout.swift \
Tests/TimelineInteractionPolicyTests.swift \
-o /tmp/TimelineInteractionPolicyTests
```

```bash
/tmp/TimelineInteractionPolicyTests
```

Then run the full macOS build command from Task 4. Expected: all exit with status 0.

- [ ] **Step 11: Verification checkpoint**

Record passing tests/build and list the modified files. Do not perform a Git commit because no repository exists.

---

### Task 6: Interaction Tuning and Visual Acceptance

**Files:**
- Modify only if evidence requires tuning: `Shared/Utils/WeekContinuousScrollPolicy.swift`
- Modify only if evidence reveals layout defects: `Views/WeekTimelineView.swift`, `Views/WeekScrollOffsetBridge.swift`, `Views/CalendarHeaderSurface.swift`
- Test: `Tests/WeekContinuousScrollPolicyTests.swift`, `Tests/TimelineInteractionPolicyTests.swift`, `Tests/CustomAppearanceTests.swift`

**Interfaces:**
- Consumes: the complete implementation from Tasks 1–5.
- Produces: verified final behavior matching every acceptance criterion in the spec.

- [ ] **Step 1: Build a fresh application bundle**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineContinuousWeekFinalCache \
xcodebuild -quiet \
-project DayTimeline.xcodeproj \
-scheme DayTimeline \
-configuration Debug \
-destination 'platform=macOS' \
-derivedDataPath /tmp/DayTimelineContinuousWeekFinal \
CODE_SIGNING_ALLOWED=NO build
```

Expected: exit status 0.

- [ ] **Step 2: Perform the macOS visual checklist**

Launch `/tmp/DayTimelineContinuousWeekFinal/Build/Products/Debug/DayTimeline.app` in a recoverable test context. Verify each item separately:

```text
1. Toolbar and weekday/task strip are pixel-identical under Follow System,
   Maroon, Neon Navy, Bone White, Black Armor, Demitasse, and Dark Soul.
2. Weekday and day number are larger, remain on one baseline, and do not clip.
3. A day with 0, 1, or 3 incomplete deadlines has no chevron.
4. A day with 4 incomplete deadlines starts expanded with an up chevron;
   collapsing shows exactly 3 and a down chevron.
5. Completing the fourth task removes the chevron without leaving blank height.
6. Slow trackpad scrolling stops at a half-week position.
7. A fast flick and a >=75%-width drag settle to one adjacent week.
8. Left goes forward; right goes backward; no gesture skips two weeks.
9. Hour labels remain pinned and aligned during horizontal movement.
10. Buffer recentering after two weeks creates no visible jump.
11. Now, date selection, vertical scrolling, block selection, task completion,
    drag-to-create, List mode, and quick calendar still work.
```

- [ ] **Step 3: Tune only from observed evidence**

If slow drags snap too often, raise `distanceThreshold` in increments of `0.05`; if deliberate flicks fail, lower `velocityThreshold` in increments of `0.10`. For every changed literal, first update the corresponding literal assertion in `WeekContinuousScrollPolicyTests`, run it to observe failure, then update production and re-run to green. Do not change buffer architecture during tuning.

- [ ] **Step 4: Run all standalone regression suites**

Compile and run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineAppAppearanceRegressionCache \
xcrun swiftc Shared/Models/AppAppearance.swift \
Tests/AppAppearanceTests.swift \
-o /tmp/DayTimelineAppAppearanceTests
/tmp/DayTimelineAppAppearanceTests

env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineCustomAppearanceRegressionCache \
xcrun swiftc Shared/Models/CustomAppearance.swift \
Tests/CustomAppearanceTests.swift \
-o /tmp/DayTimelineCustomAppearanceTests
/tmp/DayTimelineCustomAppearanceTests

env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineLifeCategoryRegressionCache \
xcrun swiftc Shared/Models/LifeCategory.swift \
Tests/LifeCategoryHierarchyPolicyTests.swift \
-o /tmp/DayTimelineLifeCategoryHierarchyPolicyTests
/tmp/DayTimelineLifeCategoryHierarchyPolicyTests

env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineBlockPresentationRegressionCache \
xcrun swiftc Shared/Models/CustomAppearance.swift \
Shared/Models/TimelineBlockPresentationPolicy.swift \
Tests/TimelineBlockPresentationPolicyTests.swift \
-o /tmp/DayTimelineBlockPresentationPolicyTests
/tmp/DayTimelineBlockPresentationPolicyTests

env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineSessionSurfaceRegressionCache \
xcrun swiftc Shared/Models/CustomAppearance.swift \
Shared/Models/TimelineBlockPresentationPolicy.swift \
Tests/SessionSurfacePresentationTests.swift \
-o /tmp/DayTimelineSessionSurfacePresentationTests
/tmp/DayTimelineSessionSurfacePresentationTests

env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineInteractionRegressionCache \
xcrun swiftc Shared/Utils/TimelineLayout.swift \
Tests/TimelineInteractionPolicyTests.swift \
-o /tmp/DayTimelineInteractionPolicyTests
/tmp/DayTimelineInteractionPolicyTests

env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineWeekScrollRegressionCache \
xcrun swiftc Shared/Utils/TimelineLayout.swift \
Shared/Utils/WeekContinuousScrollPolicy.swift \
Tests/WeekContinuousScrollPolicyTests.swift \
-o /tmp/DayTimelineWeekContinuousScrollPolicyTests
/tmp/DayTimelineWeekContinuousScrollPolicyTests
```

Every executable must exit 0. Use separate `/tmp` binaries and module caches so stale artifacts cannot mask a failure.

- [ ] **Step 5: Run the final full build after all tuning**

Repeat Step 1 from a fresh derived-data directory named `/tmp/DayTimelineContinuousWeekVerified`. Expected: `** BUILD SUCCEEDED **` or quiet exit status 0 with no compile errors.

- [ ] **Step 6: Final requirements audit**

Read `docs/superpowers/specs/2026-08-30-continuous-week-scroll-design.md` line by line and mark all acceptance criteria against observed evidence. Report any remaining visual tuning issue instead of declaring completion. Record the final test counts, build exit status, and changed-file list as the last verification checkpoint.
