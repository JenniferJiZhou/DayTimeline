# Calendar Background and Scheduled Outline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the selected background an opaque Calendar-only canvas with automatic contrast, and replace the inset Scheduled rectangle with a thin open-left outline on the Session's outer perimeter.

**Architecture:** Keep the existing device-local background identifier, but replace the global tint modifier with a Calendar-specific modifier owned by `TimelineRootView`. Compute contrast from parsed sRGB values in the appearance model, and use one reusable SwiftUI `Shape` for the open-left dashed geometry across day, week, and custom blocks.

**Tech Stack:** Swift 5, SwiftUI, `@AppStorage`, existing standalone assertion tests, Xcode macOS/iOS builds.

## Global Constraints

- Selected Calendar backgrounds use their exact HEX values at `100%` opacity.
- Background selection affects only Day, Week, Month, Year, custom-date, and custom-week Calendar presentations.
- Timer, Tasks, Stats, Settings, Category managers, editors, and sheets retain native system backgrounds.
- Fixed Calendar backgrounds use dark content at relative luminance `>= 0.45` and light content below `0.45`; Follow System adds no override.
- Actual Session opacity remains `0.56`; Scheduled Session opacity remains `0.35`.
- Scheduled outlines are `1pt`, follow the outer top/right/bottom perimeter, and contain no left vertical segment beside the 7-point Category strip.
- Category themes, custom HEX bypass, persisted data, and the SwiftData/CloudKit schema remain unchanged.
- The project is not a Git repository, so commit steps are omitted.

---

### Task 1: Add tested Calendar contrast and remove global background tinting

**Files:**
- Modify: `Shared/Models/CustomAppearance.swift:3-277`
- Modify: `Tests/CustomAppearanceTests.swift`
- Modify: `Views/CustomAppearanceView.swift:8-178`
- Modify: `Views/TimelineRootView.swift:31-68`
- Modify: `Views/RootView.swift:20-110, 380-390`
- Modify: `Views/SettingsView.swift:112-121`
- Modify: `Views/LifeCategoryManagerView.swift:94-103`
- Modify: `Views/DeadlineCategoryManagerView.swift:91-100`
- Modify: `Views/AddScheduledEventView.swift:101-108`
- Modify: `Views/AddActualSessionView.swift:71-78`
- Modify: `Views/EditScheduledEventView.swift:150-157`
- Modify: `Views/EditActualSessionView.swift:107-114`
- Modify: `Views/AddItemView.swift:40-47`
- Modify: `Views/EditDeadlineView.swift:155-162`
- Modify: `Views/PersonalTaskAddView.swift:79-86`
- Modify: `Views/PersonalTaskEditView.swift:82-89`
- Modify: `Views/TimerSetupView.swift:78-85`

**Interfaces:**
- Produces: `RGBColor.relativeLuminance: Double` using the standard linearized sRGB formula.
- Produces: `AppBackgroundChoice.calendarColorScheme: ColorScheme?`, returning `nil` for Follow System, `.light` for luminance `>= 0.45`, and `.dark` otherwise.
- Produces: `View.calendarCanvasBackground()` that reads `CustomAppearancePreferences.backgroundChoiceKey`, paints an exact opaque background color, and applies the Calendar-only color scheme.
- Removes: `View.appBackground(_:)`, `View.appBackground()`, `AppBackgroundModifier`, and every non-Calendar call site.

- [ ] **Step 1: Write the failing contrast assertions**

Extend `Tests/CustomAppearanceTests.swift` with literal expectations that catch a broken luminance branch or threshold:

```swift
assert(RGBColor(hex: "#FFFFFF")?.relativeLuminance == 1)
assert(RGBColor(hex: "#000000")?.relativeLuminance == 0)
assert(AppBackgroundChoice.system.calendarColorScheme == nil)
assert(AppBackgroundChoice.boneWhite.calendarColorScheme == .light)
assert(AppBackgroundChoice.maroon.calendarColorScheme == .dark)
assert(AppBackgroundChoice.neonNavy.calendarColorScheme == .dark)
assert(AppBackgroundChoice.blackArmor.calendarColorScheme == .dark)
assert(AppBackgroundChoice.demitasse.calendarColorScheme == .dark)
assert(AppBackgroundChoice.darkSoul.calendarColorScheme == .dark)
```

- [ ] **Step 2: Run the test to verify RED**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineCalendarCanvasModuleCache xcrun swiftc Shared/Models/CustomAppearance.swift Tests/CustomAppearanceTests.swift -o /tmp/CustomAppearanceTests
```

Expected: compilation fails because `relativeLuminance` and `calendarColorScheme` do not exist.

- [ ] **Step 3: Implement minimal luminance and contrast behavior**

Linearize each sRGB channel with:

```swift
channel <= 0.04045
    ? channel / 12.92
    : pow((channel + 0.055) / 1.055, 2.4)
```

Then return `0.2126 * red + 0.7152 * green + 0.0722 * blue`. `calendarColorScheme` parses the selected fixed HEX, compares its luminance to `0.45`, and returns `.light` for a light canvas or `.dark` for a dark canvas.

- [ ] **Step 4: Run the contrast test to verify GREEN**

Compile and execute `/tmp/CustomAppearanceTests`. Expected: exit status 0 and no assertion failure.

- [ ] **Step 5: Replace global tinting with one Calendar canvas modifier**

Replace the two old `appBackground` modifiers with:

```swift
private struct CalendarCanvasBackgroundModifier: ViewModifier {
    @AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
    private var rawValue = AppBackgroundChoice.system.rawValue

    @ViewBuilder
    func body(content: Content) -> some View {
        let choice = AppBackgroundChoice.resolved(rawValue: rawValue)
        if let color = choice.tintColor,
           let colorScheme = choice.calendarColorScheme {
            content
                .background(color.ignoresSafeArea())
                .environment(\.colorScheme, colorScheme)
        } else {
            content
        }
    }
}
```

Expose only `View.calendarCanvasBackground()`. Apply it once to `TimelineRootView`. Remove `.appBackground` from `RootView`, Settings, both Category managers, all listed editor views, and `CustomAppearanceView`; remove the now-unused background `@AppStorage` properties and helper from `RootView`. Rename the Settings section header from `App Background` to `Calendar Background`.

- [ ] **Step 6: Build macOS to verify all removed call sites**

Run the complete unsigned macOS target. Expected: exit status 0 with no missing `appBackground` references.

---

### Task 2: Draw one thin open-left Scheduled outline on the outer perimeter

**Files:**
- Modify: `Views/TimelineBlockView.swift:35-130`
- Modify: `Views/WeekTimelineView.swift:1998-2085`
- Modify: `Views/CustomTimelinePlaceholderView.swift:1070-1145`

**Interfaces:**
- Produces: `ScheduledSessionOutlineShape: Shape` with `leadingInset` and `cornerRadius` inputs.
- Consumes: an outer block rectangle and traces only its top edge from `leadingInset`, rounded right corners, right edge, and bottom edge back to `leadingInset`.
- Produces: one `1pt` `[5, 3]` dashed stroke for Scheduled blocks in day, week, and custom-date views.

- [ ] **Step 1: Add the reusable open-left Shape**

Define `ScheduledSessionOutlineShape` beside the timeline block types. Its `path(in:)` must inset the drawing rectangle by `0.5`, start at `(minX + leadingInset, minY)`, trace clockwise through the rounded top-right and bottom-right corners, end at `(minX + leadingInset, maxY)`, and never close the path or draw a left vertical segment.

- [ ] **Step 2: Move all three Scheduled overlays to the outer block**

Remove the current inset content-container overlays. Add the shared Shape as an overlay on each outer HStack after its background/frame is established:

```swift
ScheduledSessionOutlineShape(leadingInset: 7, cornerRadius: 7)
    .stroke(
        categoryColor.opacity(0.9),
        style: StrokeStyle(lineWidth: 1, dash: [5, 3])
    )
```

Use corner radius `8` for the day block and `7` for week/custom blocks. Apply only for Scheduled kinds. Keep the 7-point strip, solid start marker, fill opacity, and tap geometry unchanged.

- [ ] **Step 3: Parse and statically inspect the three views**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineCalendarCanvasModuleCache xcrun swiftc -frontend -parse Views/TimelineBlockView.swift Views/WeekTimelineView.swift Views/CustomTimelinePlaceholderView.swift
rg -n 'lineWidth: 1, dash: \[5, 3\]' Views/TimelineBlockView.swift Views/WeekTimelineView.swift Views/CustomTimelinePlaceholderView.swift
```

Expected: parsing succeeds and each file has one `1pt` Scheduled dash use. Inspect the outer placement to confirm none is attached to a content-only container.

- [ ] **Step 4: Build iOS to verify shared SwiftUI geometry**

Run the complete unsigned iOS target. Expected: exit status 0.

---

### Task 3: Final regression verification

**Files:**
- Modify only if verification exposes a defect in files already listed above.

**Interfaces:**
- Consumes every interface from Tasks 1-2.
- Produces a verified Calendar-only solid background and consistent Scheduled outline on macOS and iOS.

- [ ] **Step 1: Run all focused appearance tests**

Compile and execute `CustomAppearanceTests`, `TimelineBlockPresentationPolicyTests`, and `AppAppearanceTests`. Expected: all exit 0.

- [ ] **Step 2: Check background scope**

Run:

```bash
rg -n 'appBackground\(' Views
rg -n 'calendarCanvasBackground\(' Views
```

Expected: no `appBackground` call remains; exactly one Calendar canvas call appears at `TimelineRootView` plus the modifier declaration. Settings and editor roots contain no custom-background modifier.

- [ ] **Step 3: Build both complete targets**

Run fresh unsigned macOS and iOS builds. Expected: both exit 0.

- [ ] **Step 4: Visual acceptance**

Select every fixed Calendar Background in Day, Week, Month, Year, custom-date, and custom-week modes. Confirm the canvas uses the exact solid color; dark choices show light Calendar content, Bone White shows dark Calendar content; other tabs and all Settings/editor pages retain system backgrounds. Confirm Scheduled blocks have a thin outer top/right/bottom dashed line with no left vertical line beside the solid Category strip.
