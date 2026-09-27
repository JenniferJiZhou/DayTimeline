# Three-Week Circular Calendar Scroller Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the stalled 20,001-item week collection with a three-slot circular carousel whose slow movement is continuous, whose fast flick snaps one week, and whose visible weeks share one vertical scroll source.

**Architecture:** A pure state machine owns a continuous logical week position and a three-index working set. Platform-native composite hosts apply horizontal transforms without per-frame SwiftUI invalidation; each composite contains one vertical scroll view shared by all three body canvases. Directional snapshot loading fills only the neighbor revealed by the gesture, and content changes replace only one of the three live roots.

**Tech Stack:** Swift 5, SwiftUI, SwiftData, Foundation, CoreGraphics, UIKit/UIGestureRecognizer/UIScrollView on iOS 17+, AppKit/NSEvent/NSScrollView on macOS 14+, standalone Swift policy tests, Xcode 17 toolchain.

**Spec:** `docs/superpowers/specs/2026-08-31-three-week-circular-carousel-design.md`

## Global Constraints

- Maintain exactly three live logical week slots: previous, center, and next.
- Slow horizontal input below `0.65` pages/second stops at its exact fractional release position.
- Fast horizontal input at or above `0.65` pages/second snaps to exactly one adjacent week in `0.20` seconds.
- Horizontal intent requires 8 points of movement and horizontal movement at least `1.15` times vertical movement.
- All visible week bodies use one native vertical scroll view; vertical alignment may not depend on dominant-page messaging.
- The settled current week is always present; an active horizontal gesture requests only its directional neighbor, plus the opposite neighbor only after a direction reversal.
- Missing neighbor data shows an empty calendar grid in that slot, never a full-screen loading overlay.
- Horizontal frame updates stay inside the native composite host and do not publish per-frame SwiftUI state.
- Day remains the default launch mode.
- Preserve List mode, Now, quick calendar, deadline folding/completion, session editing, memo editing, and drag-to-create behavior.
- Do not change colors, opacity, textures, task retention, or Day view behavior.
- Do not add third-party dependencies.
- The project directory is not a Git repository. Replace commit steps with explicit verification checkpoints; do not initialize Git.

---

## File Structure

- Create `Shared/Utils/CircularWeekCarouselPolicy.swift`: continuous position, visible-index, three-slot, intent, snap, and recenter decisions with no UI dependency beyond `CoreGraphics`.
- Create `Tests/CircularWeekCarouselPolicyTests.swift`: literal tests for negative positions, slow release, fast snap, axis arbitration, one-week cap, and 100-boundary continuity.
- Create `Shared/Utils/CircularWeekWorkingSet.swift`: three-snapshot retention and directional request decisions.
- Create `Tests/CircularWeekWorkingSetTests.swift`: loading and eviction tests.
- Create `Views/CircularWeekTimelineHost.swift`: SwiftUI-facing page-band contract, callbacks, and conditional platform routing.
- Create `Views/CircularWeekTimelineHost+iOS.swift`: three header/body/footer hosting slots, one vertical `UIScrollView`, horizontal pan arbitration, transforms, snap animation, and slot rotation.
- Create `Views/CircularWeekTimelineHost+macOS.swift`: equivalent AppKit composite with trackpad phase/velocity capture.
- Create `Views/WeekTimelinePageBands.swift`: extracted header, body, and footer views for one logical week, with existing calendar interactions.
- Modify `Views/WeekTimelineView.swift`: own logical position and three-snapshot working set, provide page bands, and route navigation.
- Modify `Shared/Models/WeekTimelineSnapshot.swift`: expose immutable snapshot inputs needed by the page bands.
- Modify `DayTimeline.xcodeproj/project.pbxproj` only if the project does not automatically register newly created source files.
- Remove `Views/VirtualWeekScroller.swift`, `Views/VirtualWeekScroller+iOS.swift`, `Views/VirtualWeekScroller+macOS.swift`, `Shared/Utils/VirtualWeekIndexPolicy.swift`, `Shared/Utils/WeekSnapshotWindowPolicy.swift`, `Shared/Utils/WeekTimelineSnapshotCache.swift`, and the multi-page vertical sink implementation after the replacement passes Stage 2.

---

### Task 1: Pure Carousel State and Snap Policy

**Files:**
- Create: `Shared/Utils/CircularWeekCarouselPolicy.swift`
- Create: `Tests/CircularWeekCarouselPolicyTests.swift`

**Interfaces:**
- Produces `WeekGestureAxis`, `CircularWeekSnapDecision`, `CircularWeekWindow`, and `CircularWeekCarouselPolicy`.
- `CircularWeekWindow` exposes `anchorIndex: Int`, `fraction: CGFloat`, and `liveIndices: [Int]`.
- `CircularWeekCarouselPolicy.window(for:)`, `axis(totalX:totalY:)`, and `release(position:startPosition:velocityX:velocityY:)` are consumed by both platform hosts.
- Positive normalized velocity moves toward later logical weeks; negative normalized velocity moves toward earlier logical weeks.

- [ ] **Step 1: Write the failing policy test**

```swift
import CoreGraphics

@main
enum CircularWeekCarouselPolicyTests {
    static func main() {
        assert(CircularWeekCarouselPolicy.axis(totalX: 7, totalY: 0) == .undetermined)
        assert(CircularWeekCarouselPolicy.axis(totalX: 12, totalY: 5) == .horizontal)
        assert(CircularWeekCarouselPolicy.axis(totalX: 10, totalY: 10) == .vertical)

        let positive = CircularWeekCarouselPolicy.window(for: 12.35)
        assert(positive.anchorIndex == 12)
        assert(abs(positive.fraction - 0.35) < 0.0001)
        assert(positive.liveIndices == [11, 12, 13])

        let negative = CircularWeekCarouselPolicy.window(for: -0.20)
        assert(negative.anchorIndex == -1)
        assert(abs(negative.fraction - 0.80) < 0.0001)
        assert(negative.liveIndices == [-2, -1, 0])

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4,
            velocityX: 0.40,
            velocityY: 0.05
        ) == .free(position: 4.35))

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4,
            velocityX: 0.80,
            velocityY: 0.05
        ) == .snap(target: 5))

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4,
            velocityX: -0.80,
            velocityY: 0.05
        ) == .snap(target: 3))

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4.35,
            velocityX: -0.80,
            velocityY: 0.05
        ) == .snap(target: 4))

        for index in -100...100 {
            assert(CircularWeekCarouselPolicy.window(
                for: CGFloat(index) + 0.4
            ).liveIndices.count == 3)
        }
    }
}
```

- [ ] **Step 2: Compile without the production file and verify RED**

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineCircularPolicyRed \
xcrun swiftc Tests/CircularWeekCarouselPolicyTests.swift \
-o /tmp/CircularWeekCarouselPolicyTests
```

Expected: compilation fails because `CircularWeekCarouselPolicy` does not exist.

- [ ] **Step 3: Implement the minimal pure policy**

```swift
import CoreGraphics

enum WeekGestureAxis: Equatable { case undetermined, horizontal, vertical }

enum CircularWeekSnapDecision: Equatable {
    case free(position: CGFloat)
    case snap(target: Int)
}

struct CircularWeekWindow: Equatable {
    let anchorIndex: Int
    let fraction: CGFloat
    var liveIndices: [Int] { [anchorIndex - 1, anchorIndex, anchorIndex + 1] }
}

enum CircularWeekCarouselPolicy {
    static let intentDistance: CGFloat = 8
    static let horizontalDominance: CGFloat = 1.15
    static let snapVelocity: CGFloat = 0.65

    static func axis(totalX: CGFloat, totalY: CGFloat) -> WeekGestureAxis {
        guard hypot(totalX, totalY) >= intentDistance else { return .undetermined }
        return abs(totalX) >= abs(totalY) * horizontalDominance
            ? .horizontal : .vertical
    }

    static func window(for position: CGFloat) -> CircularWeekWindow {
        let anchor = Int(floor(position))
        return CircularWeekWindow(
            anchorIndex: anchor,
            fraction: position - CGFloat(anchor)
        )
    }

    static func release(
        position: CGFloat,
        startPosition: CGFloat,
        velocityX: CGFloat,
        velocityY: CGFloat
    ) -> CircularWeekSnapDecision {
        guard abs(velocityX) >= snapVelocity,
              abs(velocityX) >= abs(velocityY) * horizontalDominance else {
            return .free(position: position)
        }
        let target = velocityX > 0
            ? Int(floor(startPosition)) + 1
            : Int(ceil(startPosition)) - 1
        return .snap(target: target)
    }
}
```

- [ ] **Step 4: Compile with the production file, run the binary, and verify GREEN**

Expected: compilation succeeds and the binary exits 0.

- [ ] **Step 5: Run existing snap/index policy binaries as a regression checkpoint**

Require the old policy tests to remain green until the old path is removed in Task 7.

---

### Task 2: Three-Snapshot Directional Working Set

**Files:**
- Create: `Shared/Utils/CircularWeekWorkingSet.swift`
- Create: `Tests/CircularWeekWorkingSetTests.swift`

**Interfaces:**
- Produces `HorizontalWeekDirection`, `CircularWeekWorkingSet<Value>.value(for:)`, `request(direction:around:)`, `insert(_:for:around:)`, and `replaceCenter(_:at:)`.
- The Week view consumes returned logical indices and performs actual snapshot construction.

- [ ] **Step 1: Write a failing working-set test**

```swift
import Foundation

@main
enum CircularWeekWorkingSetTests {
    static func main() {
        var set = CircularWeekWorkingSet<String>()
        set.replaceCenter("week-10", at: 10)
        assert(set.request(direction: .later, around: 10) == 11)
        set.insert("week-11", for: 11, around: 10)
        assert(set.request(direction: .later, around: 10) == nil)
        assert(set.request(direction: .earlier, around: 10) == 9)
        set.insert("week-9", for: 9, around: 10)
        assert(Set(set.values.keys) == Set([9, 10, 11]))

        set.insert("week-12", for: 12, around: 11)
        assert(Set(set.values.keys) == Set([10, 11, 12]))
        assert(set.values[9] == nil)
    }
}
```

- [ ] **Step 2: Compile without the production file and verify RED**

Expected: missing `CircularWeekWorkingSet` and `HorizontalWeekDirection` errors.

- [ ] **Step 3: Implement bounded storage**

```swift
enum HorizontalWeekDirection: Equatable { case earlier, later }

struct CircularWeekWorkingSet<Value> {
    private(set) var values: [Int: Value] = [:]

    mutating func replaceCenter(_ value: Value, at index: Int) {
        values = [index: value]
    }

    func value(for index: Int) -> Value? { values[index] }

    func request(direction: HorizontalWeekDirection, around index: Int) -> Int? {
        let requested = index + (direction == .later ? 1 : -1)
        return values[requested] == nil ? requested : nil
    }

    mutating func insert(_ value: Value, for index: Int, around anchor: Int) {
        values[index] = value
        let retained = Set([anchor - 1, anchor, anchor + 1])
        values = values.filter { retained.contains($0.key) }
    }
}
```

- [ ] **Step 4: Compile, run, and verify GREEN**

Require exit 0 and confirm the working set never retains more than three values.

---

### Task 3: Stage 1 Native Interaction Proof

**Files:**
- Create: `Views/CircularWeekTimelineHost.swift`
- Create: `Views/CircularWeekTimelineHost+iOS.swift`
- Create: `Views/CircularWeekTimelineHost+macOS.swift`
- Create: `Views/CircularWeekInteractionProofView.swift`
- Create: `Tests/CircularWeekHostSourceTests.swift`

**Interfaces:**
- `CircularWeekPageBands` contains `logicalIndex`, `header`, `body`, `footer`, `headerHeight`, `bodyHeight`, and `footerHeight`.
- `CircularWeekTimelineCallbacks` contains `onHorizontalIntent`, `onPositionChanged`, `onSettled`, and `onVerticalOffsetChanged`.
- `CircularWeekTimelineHost` consumes a three-element `[CircularWeekPageBands]`, `initialPosition`, `contentVersion`, and callbacks.

- [ ] **Step 1: Write a failing structural source test**

```swift
import Foundation

@main
enum CircularWeekHostSourceTests {
    static func main() throws {
        let ios = try String(contentsOfFile: "Views/CircularWeekTimelineHost+iOS.swift")
        let mac = try String(contentsOfFile: "Views/CircularWeekTimelineHost+macOS.swift")
        assert(ios.contains("private let bodyScrollView = UIScrollView"))
        assert(mac.contains("private let bodyScrollView = NSScrollView"))
        assert(!ios.contains("UICollectionView"))
        assert(!mac.contains("NSCollectionView"))
        assert(ios.contains("CircularWeekCarouselPolicy.release"))
        assert(mac.contains("CircularWeekCarouselPolicy.release"))
    }
}
```

- [ ] **Step 2: Run the source test and verify RED**

Expected: file-not-found failure because the platform hosts do not exist.

- [ ] **Step 3: Add the cross-platform contract**

```swift
struct CircularWeekPageBands: Identifiable {
    let logicalIndex: Int
    let header: AnyView
    let body: AnyView
    let footer: AnyView
    let headerHeight: CGFloat
    let bodyHeight: CGFloat
    let footerHeight: CGFloat
    var id: Int { logicalIndex }
}

struct CircularWeekTimelineCallbacks {
    var onHorizontalIntent: (HorizontalWeekDirection) -> Void
    var onPositionChanged: (CGFloat) -> Void
    var onSettled: (CGFloat) -> Void
    var onVerticalOffsetChanged: (CGFloat) -> Void
}
```

- [ ] **Step 4: Implement the iOS proof host**

Use one `UIScrollView` named `bodyScrollView` with vertical-only content and three hosting roots for the body. Use clipped header/footer containers with three corresponding hosting roots. Attach one horizontal `UIPanGestureRecognizer`; after the 8-point axis decision, update only native frames/transforms. On release, call `CircularWeekCarouselPolicy.release`, animate a qualifying target for 0.20 seconds, and report only semantic position changes to SwiftUI.

- [ ] **Step 5: Implement the macOS proof host**

Use one `NSScrollView` named `bodyScrollView`, three body hosting roots, and three header/footer roots. Route horizontal-dominant `scrollWheel` phases into the same normalized state machine. Preserve the last 80 ms of non-momentum horizontal samples and call the pure release policy at finger-phase end rather than `didEndLiveScroll`.

- [ ] **Step 6: Add deterministic proof bands**

`CircularWeekInteractionProofView` supplies three numbered colored grids with identical 24-hour height. It shows the continuous logical position in a small debug label and counts live roots; it must always display `3`.

- [ ] **Step 7: Run policy/source tests and both platform builds**

Require all new tests to exit 0, generic iOS Simulator build success, and macOS build success before production calendar content is connected.

- [ ] **Step 8: Exercise the Stage 1 proof**

Perform slow releases at approximately 25%, 50%, and 75%; fast flick both directions; vertical scroll at a 50/50 horizontal split; reverse direction mid-gesture; and cross 100 logical boundaries. Record any jump, unintended snap, or vertical mismatch as a Stage 1 failure and do not start Task 4 until corrected.

---

### Task 4: Extract Production Week Page Bands

**Files:**
- Create: `Views/WeekTimelinePageBands.swift`
- Modify: `Views/WeekTimelineView.swift`
- Test: `Tests/WeekTimelinePageBandsSourceTests.swift`

**Interfaces:**
- Produces `WeekTimelinePageBands.make(snapshot:logicalIndex:viewportMetrics:callbacks:) -> CircularWeekPageBands`.
- Consumes existing `WeekTimelineBufferWeek`, `WeekTimelineDay`, timeline block views, deadline/tiny-task callbacks, and appearance preferences.
- No band may create a vertical `ScrollView`.

- [ ] **Step 1: Write the failing source boundary test**

The test reads `Views/WeekTimelinePageBands.swift`, requires `headerBand`, `bodyBand`, and `footerBand`, and asserts the file does not contain `ScrollView(.vertical)` or `WeekVerticalScrollBridge`.

- [ ] **Step 2: Verify RED**

Expected: file-not-found failure.

- [ ] **Step 3: Move the existing header rendering into `headerBand`**

Preserve weekday/date typography, today dot, tasks, all-day events, deadline folding, common header metrics, and all existing callbacks. The header width remains exactly seven equal day columns.

- [ ] **Step 4: Move the 24-hour grid into `bodyBand`**

Preserve session/event blocks, overlap layout, current-time indicator, selection, editing, and drag-to-create. Return a fixed `24 * 56` point body height and do not wrap it in a vertical scroll view.

- [ ] **Step 5: Move the tiny-task footer into `footerBand`**

Preserve completion delay, add/edit/delete actions, collapse state, and common footer metrics.

- [ ] **Step 6: Run the source boundary test and existing visual policy tests**

Require all tests to exit 0 and both platform builds to succeed.

---

### Task 5: Directional Real-Data Integration

**Files:**
- Modify: `Views/WeekTimelineView.swift`
- Modify: `Shared/Models/WeekTimelineSnapshot.swift`
- Test: `Tests/WeekDirectionalLoadingSourceTests.swift`

**Interfaces:**
- `WeekTimelineView` owns `logicalPosition: CGFloat` and `CircularWeekWorkingSet<WeekTimelineBufferWeek>`.
- `loadLogicalWeek(_:)` builds exactly one week through the existing `makeWeeks(weekStarts:)` path.
- `handleHorizontalIntent(_:)` requests one neighbor through `CircularWeekWorkingSet.request(direction:around:)`.

- [ ] **Step 1: Write a failing loading source test**

Require `WeekTimelineView.swift` to contain `handleHorizontalIntent`, `loadLogicalWeek`, and `CircularWeekWorkingSet<WeekTimelineBufferWeek>`, and reject `WeekSnapshotWindowPolicy.requestedLogicalIndices` and any loading `ProgressView` in the week timeline path.

- [ ] **Step 2: Verify RED**

Expected: the new identifiers are absent and the old prefetch path is still present.

- [ ] **Step 3: Initialize only the settled week**

On appearance, compute logical index 0, build one `WeekTimelineBufferWeek`, place it with `replaceCenter`, and provide empty-grid bands for missing neighboring slots.

- [ ] **Step 4: Load only the directional neighbor**

On the first horizontal direction callback, request and build only `anchor ± 1`. On reversal, request the opposite side. On a full boundary crossing, rotate retention around the new anchor and request the new leading neighbor.

- [ ] **Step 5: Make store invalidation local**

Rebuild only the three keys currently in `workingSet.values`. Increment a content version associated with each changed logical key so the native host replaces only those roots.

- [ ] **Step 6: Connect navigation semantics**

Update `anchorDate` only when the dominant integer week changes. `Now` and date-picker navigation replace the center snapshot immediately for distant targets and use the 0.20-second snap only for an adjacent target.

- [ ] **Step 7: Verify the loading test, existing feature tests, and builds**

Require no full-screen Loading page, no five/nine-week prefetch, all standalone tests green, and both platform builds successful.

---

### Task 6: Production Interaction and Performance Verification

**Files:**
- Modify: `Views/CircularWeekTimelineHost+iOS.swift`
- Modify: `Views/CircularWeekTimelineHost+macOS.swift`
- Modify: `Views/WeekTimelineView.swift`
- Create: `Tests/CircularWeekAcceptanceSourceTests.swift`

**Interfaces:**
- Consumes the Stage 1 host and real page bands.
- Produces no new public API; this task closes observed integration gaps only.

- [ ] **Step 1: Add failing acceptance-source assertions**

Require exactly one body scroll declaration per platform host, no collection view types, no `reloadData`, no `WeekVerticalScrollSink`, and no `ProgressView` in the timeline-loading path.

- [ ] **Step 2: Run and verify RED against any remaining old path**

Expected: at least one assertion fails until old integration references are removed.

- [ ] **Step 3: Run the real-data gesture matrix**

Test slow 25/50/75% releases, fast earlier/later flicks, direction reversal, vertical scrolling at a 50/50 split, taps, event editing, deadline folding, tiny-task operations, drag-to-create, Now, List/Timeline switching, and 100 boundaries in each direction.

- [ ] **Step 4: Instrument snapshot construction and main-thread stalls**

Measure each one-week build with `ContinuousClock`. During horizontal interaction, record any build or host-root replacement exceeding 50 ms as a failure. Do not hide failures by delaying them until after the gesture.

- [ ] **Step 5: Fix only evidence-backed failures and rerun the matrix**

For every failure, record the triggering gesture and responsible component before changing code. Repeat until there is no full-screen loader, no vertical mismatch over 1 point, no unintended slow snap, and no skipped fast snap.

- [ ] **Step 6: Run both platform builds and every standalone regression binary**

Require iOS build exit 0, macOS build exit 0, and all current/new standalone test binaries exit 0.

---

### Task 7: Remove the Failed Virtual Collection Path

**Files:**
- Delete: `Views/VirtualWeekScroller.swift`
- Delete: `Views/VirtualWeekScroller+iOS.swift`
- Delete: `Views/VirtualWeekScroller+macOS.swift`
- Delete: `Shared/Utils/VirtualWeekIndexPolicy.swift`
- Delete: `Shared/Utils/WeekSnapshotWindowPolicy.swift`
- Delete: `Shared/Utils/WeekTimelineSnapshotCache.swift`
- Delete: obsolete matching tests after equivalent new coverage passes
- Modify: `Views/WeekTimelineView.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj` if it contains explicit references

**Interfaces:**
- The only active Week timeline scrolling API after this task is `CircularWeekTimelineHost`.

- [ ] **Step 1: Confirm equivalent new coverage is green**

Run Tasks 1, 2, 3, 4, 5, and 6 tests. Stop if any replacement behavior is not covered or failing.

- [ ] **Step 2: Remove old source references from the Week view and project**

Search for `VirtualWeekScroller`, `VirtualWeekIndexPolicy`, `WeekSnapshotWindowPolicy`, `WeekVerticalScrollSink`, and `reloadData`. The production Week path must contain none of them.

- [ ] **Step 3: Delete the obsolete source files**

Delete only the exact files listed above after confirming no other target consumes them.

- [ ] **Step 4: Run the acceptance source test and both clean builds**

Require all source assertions and both platforms to pass with the old files absent.

---

### Task 8: Final Runtime Acceptance

**Files:**
- Modify only files implicated by a reproduced final-check failure.

**Interfaces:**
- No new interfaces; this is the release gate.

- [ ] **Step 1: Verify default launch behavior**

Confirm `TimelineRootView` still initializes `viewMode` to `.day`.

- [ ] **Step 2: Run the full standalone test suite**

Compile every relevant standalone test against current production sources and require every binary to exit 0.

- [ ] **Step 3: Run fresh clean iOS and macOS builds serially**

Use separate derived-data directories, disable signing for verification, and require `** BUILD SUCCEEDED **` for both.

- [ ] **Step 4: Perform final real-app gesture checks**

With real events/tasks: slowly park between weeks, vertically scroll from both visible halves, fast-flick each direction, alternate rapidly, traverse at least 100 weeks, use Now, and return from List. Reject any full-screen spinner, vertical split, skipped snap, date mismatch, or boundary.

- [ ] **Step 5: Report evidence, not expectation**

Report exact build results, test count, runtime gesture matrix result, and any remaining hand-feel limitation. Do not claim Apple-like smoothness unless the actual gesture path passed.
