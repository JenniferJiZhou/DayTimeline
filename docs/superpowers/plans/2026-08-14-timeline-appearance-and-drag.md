# Timeline Appearance and Drag Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a three-way app appearance preference, strengthen timeline parent-category rails, correct Day drag coordinates, and make Week view Monday-first.

**Architecture:** Keep appearance as a small shared value type persisted with `AppStorage` and applied once at the app root. Keep time-coordinate normalization and Monday-first week calculation in pure shared policies so Day and Week views consume one testable source of truth without changing stored dates or recurrence behavior.

**Tech Stack:** Swift 5, SwiftUI, Foundation Calendar, AppStorage, standalone Swift policy tests, Xcode 17 multiplatform build.

## Global Constraints

- Parent-category rails are exactly 7 pt in Day and Week timeline blocks.
- Appearance choices are exactly System, Light, and Dark and apply to the whole app.
- Day and Week retain 15-minute drag snapping through `TimelineDragSelection`.
- Week always displays Monday through Sunday without changing global calendar or persistence semantics.
- Do not install the app; the user installs from Xcode.
- The directory is not a Git repository, so commit steps are intentionally omitted.

---

### Task 1: Shared Timeline Coordinate and Monday-First Policies

**Files:**
- Modify: `Shared/Utils/TimelineLayout.swift`
- Create: `Tests/TimelineInteractionPolicyTests.swift`

**Interfaces:**
- Produces: `TimelineInteractionPolicy.timelineYPosition(_:topInset:) -> CGFloat`
- Produces: `MondayFirstWeekPolicy.calendar(from:) -> Calendar`
- Produces: `MondayFirstWeekPolicy.weekStart(containing:calendar:) -> Date`

- [ ] **Step 1: Write failing policy tests**

Test that 16 pt becomes timeline position 0, 88 pt becomes 72 pt, zero inset is unchanged, a Wednesday resolves to the preceding Monday, and a Sunday resolves to the preceding Monday.

- [ ] **Step 2: Run the standalone test and confirm missing policy symbols fail compilation**

Run `xcrun swiftc Shared/Utils/TimelineLayout.swift Tests/TimelineInteractionPolicyTests.swift -o /tmp/TimelineInteractionPolicyTests`.

- [ ] **Step 3: Implement the minimal pure policies**

Clamp `y - topInset` at zero. Copy the supplied calendar, set `firstWeekday = 2` and `minimumDaysInFirstWeek = 4`, then derive the start of `.weekOfYear` and normalize it to start-of-day.

- [ ] **Step 4: Run the standalone test and confirm it passes**

Run the compiled `/tmp/TimelineInteractionPolicyTests` and require exit status 0.

### Task 2: Day Drag Accuracy and Monday-First Week Rendering

**Files:**
- Modify: `Views/DayTimelineView.swift`
- Modify: `Views/WeekTimelineView.swift`

**Interfaces:**
- Consumes: `TimelineInteractionPolicy.timelineYPosition(_:topInset:)`
- Consumes: `MondayFirstWeekPolicy.calendar(from:)` and `weekStart(containing:calendar:)`

- [ ] **Step 1: Normalize both Day drag points before creating selections**

Convert `value.startLocation.y` and `value.location.y` through the shared policy with Day's `verticalPadding`. Leave Week's local positions unchanged because its timeline begins at zero.

- [ ] **Step 2: Make Week view use a local Monday-first calendar**

Resolve the injected calendar in `WeekTimelineView.init`, derive `weekStart` through the shared policy, and continue using that resolved calendar for dates, title, navigation, occurrence lookup, and the timeline overview.

- [ ] **Step 3: Re-run policy tests**

Require the standalone policy test to exit 0.

### Task 3: Three-Way App Appearance Preference

**Files:**
- Create: `Shared/Models/AppAppearance.swift`
- Create: `Tests/AppAppearanceTests.swift`
- Modify: `DayTimelineApp.swift`
- Modify: `Views/SettingsView.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces: `AppAppearance: String, CaseIterable, Identifiable`
- Produces: `AppAppearance.preferredColorScheme -> ColorScheme?`
- Persists: `dayTimeline.appearance` with default `system`

- [ ] **Step 1: Write the failing appearance value tests**

Assert raw values `system`, `light`, and `dark`, stable display names, and exactly three cases before the type exists.

- [ ] **Step 2: Run the standalone test and confirm the missing type fails compilation**

Run `xcrun swiftc Shared/Models/AppAppearance.swift Tests/AppAppearanceTests.swift -o /tmp/AppAppearanceTests` after creating only the test; expect failure because the production file/type is absent.

- [ ] **Step 3: Implement `AppAppearance` and add it to the main target**

Use stable lowercase raw values and user-facing names `System`, `Light`, and `Dark`. Add one file reference and one Sources build entry to the Xcode project.

- [ ] **Step 4: Add the Settings appearance picker**

Bind a segmented picker in a new `Appearance` section to `@AppStorage("dayTimeline.appearance")`, using `AppAppearance.system.rawValue` as the default.

- [ ] **Step 5: Apply the preference at the app root**

Read the same `AppStorage` value in `DayTimelineApp` and apply `.preferredColorScheme` to `RootView`; unknown stored values fall back to System.

- [ ] **Step 6: Run the appearance tests and require exit status 0**

Compile and run the standalone test.

### Task 4: Seven-Point Parent Category Rails and Full Verification

**Files:**
- Modify: `Views/TimelineBlockView.swift`
- Modify: `Views/WeekTimelineView.swift`

**Interfaces:**
- Changes the parent-category rail width from 5 pt to 7 pt in both renderers.

- [ ] **Step 1: Change both rail widths to exactly 7**

Do not change scheduled dash width, background opacity, content spacing, or block corner radii.

- [ ] **Step 2: Run all standalone policy tests**

Run life-category, block-presentation, timeline-interaction, and appearance tests; require exit status 0 for all.

- [ ] **Step 3: Build macOS**

Run `xcodebuild` for scheme `DayTimeline`, destination `platform=macOS`, with a fresh DerivedData path and `CODE_SIGNING_ALLOWED=NO`; require `BUILD SUCCEEDED`.

- [ ] **Step 4: Build generic iOS Simulator**

Run `xcodebuild` for scheme `DayTimeline`, destination `generic/platform=iOS Simulator`, with a fresh DerivedData path and `CODE_SIGNING_ALLOWED=NO`; require `BUILD SUCCEEDED`.

- [ ] **Step 5: Audit the final source**

Confirm exactly two timeline rail frames use width 7, Day supplies its 16 pt inset to coordinate normalization, Week resolves Monday-first locally, and one root-level preferred color scheme consumes the stored appearance.
