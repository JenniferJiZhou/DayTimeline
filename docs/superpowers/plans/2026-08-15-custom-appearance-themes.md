# Custom Appearance Themes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add four complete Category themes and seven app-background choices, make calendar canvases show the selected background tint, and keep Scheduled Session dashed borders confined to the content area beside the Category strip.

**Architecture:** Keep persisted Category color names unchanged and resolve named preset roles through a device-local selected theme at display time. Put palette data, HEX parsing, deterministic one-to-one role mapping, preference keys, and the reusable background modifier in focused appearance files; let existing `CategoryColor` remain the single rendering gateway. Observe the same preference keys at the app root so theme/background changes invalidate the visible hierarchy immediately without changing SwiftData or CloudKit rows.

**Tech Stack:** Swift 5, SwiftUI, `@AppStorage`/`UserDefaults`, SwiftData-compatible existing models, standalone Swift assertion tests, Xcode macOS and iOS builds.

## Global Constraints

- Preserve the current Default theme and all existing persisted Category color names.
- Provide exactly four Category themes with ten colors each: Default, Modern Earth, Aurora Ember, and Electric Bloom.
- Map named preset roles one-to-one in Default list order by nearest squared sRGB distance, using palette order to break ties.
- Values in `custom:#RRGGBB` format bypass theme mapping and keep the existing invalid-HEX gray fallback.
- Provide Follow System plus Maroon `#390007`, Neon Navy `#131940`, Bone White `#D6D1C0`, Black Armor `#030303`, Demitasse `#40342B`, and Dark Soul `#515159`.
- Apply a selected background tint at `0.30` opacity while retaining native card, field, control, toolbar, and material surfaces.
- Actual Session opacity is `0.56`; Scheduled Session opacity is `0.35` in day, week, and custom timelines.
- Preserve Scheduled Session dashed borders only around the content region to the right of the solid left Category strip.
- Day, Week, Month, Year, custom-date, and custom-week calendar canvases show the selected App Background tint at `0.30` opacity.
- Keep the existing system/light/dark preference independent from Custom Appearance.
- Do not change the SwiftData or CloudKit schema.
- The project is not a Git repository, so commit steps are omitted.

---

### Task 1: Add tested appearance palettes and deterministic mapping

**Files:**
- Create: `Shared/Models/CustomAppearance.swift`
- Create: `Tests/CustomAppearanceTests.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces: `CategoryTheme: String, CaseIterable, Identifiable` with `.default`, `.modernEarth`, `.auroraEmber`, and `.electricBloom`.
- Produces: `CategoryTheme.presetRoles: [String]`, `displayName`, `swatches`, `mappedHex(forPresetRole:)`, and `color(forPresetRole:)`.
- Produces: `AppBackgroundChoice: String, CaseIterable, Identifiable` with `.system`, `.maroon`, `.neonNavy`, `.boneWhite`, `.blackArmor`, `.demitasse`, and `.darkSoul`.
- Produces: `CustomAppearancePreferences.categoryThemeKey` and `backgroundChoiceKey`, plus safe raw-value fallback helpers.
- Produces: reusable `Color(hexRGB:)` and an internal numeric RGB representation for deterministic distance tests.

- [ ] **Step 1: Write the failing palette test**

Create a standalone assertion test that checks exact cases, exact HEX arrays, ten unique swatches per theme, valid parsing, fallback behavior, custom-color bypass support, and deterministic mapping:

```swift
import SwiftUI

@main
enum CustomAppearanceTests {
    static func main() {
        assert(CategoryTheme.allCases == [.default, .modernEarth, .auroraEmber, .electricBloom])
        assert(CategoryTheme.presetRoles == [
            "lightPink", "pink", "orange", "yellow", "lightGreen",
            "green", "teal", "blue", "deepBlue", "purple",
        ])
        assert(CategoryTheme.allCases.allSatisfy { $0.swatches.count == 10 })
        assert(CategoryTheme.allCases.allSatisfy { Set($0.swatches.map(\.hex)).count == 10 })
        assert(CategoryTheme.modernEarth.swatches.map(\.hex) == [
            "#F2E9D8", "#59718A", "#2F6F6D", "#E07A47", "#D4A72C",
            "#8FA68F", "#C47C8A", "#5B3462", "#303238", "#A58FA6",
        ])
        assert(CategoryTheme.auroraEmber.swatches.map(\.hex) == [
            "#07161B", "#0D3336", "#17545A", "#2B7378", "#86BEC1",
            "#D2AF78", "#F3A066", "#E9653F", "#F05F50", "#4C46C8",
        ])
        assert(CategoryTheme.electricBloom.swatches.map(\.hex) == [
            "#FE6237", "#FFB62E", "#7CC3FF", "#4164FF", "#FF6B75",
            "#8B5CF6", "#38D4C5", "#35A76F", "#18254A", "#AAB8C8",
        ])
        for theme in CategoryTheme.allCases {
            let mapped = CategoryTheme.presetRoles.compactMap(theme.mappedHex(forPresetRole:))
            assert(mapped.count == 10)
            assert(Set(mapped).count == 10)
            assert(mapped == CategoryTheme.presetRoles.compactMap(theme.mappedHex(forPresetRole:)))
        }
        assert(CategoryTheme.resolved(rawValue: "removed") == .default)
        assert(AppBackgroundChoice.resolved(rawValue: "removed") == .system)
        assert(AppBackgroundChoice.allCases.count == 7)
    }
}
```

- [ ] **Step 2: Run the test to verify RED**

Run:

```bash
xcrun swiftc Shared/Models/CustomAppearance.swift Tests/CustomAppearanceTests.swift -o /tmp/CustomAppearanceTests
```

Expected: FAIL because `CustomAppearance.swift`, `CategoryTheme`, and `AppBackgroundChoice` do not exist.

- [ ] **Step 3: Implement the appearance model**

Create concrete palette value types and enums. The mapping implementation must iterate `presetRoles` in order, maintain an array of unassigned swatches, choose the minimum tuple `(squaredDistance, paletteIndex)`, and remove the chosen swatch before continuing. Default uses the exact numeric equivalents of the current `CategoryColor` preset rendering; all non-Default themes use the approved HEX values verbatim.

Use these stable preference APIs:

```swift
enum CustomAppearancePreferences {
    static let categoryThemeKey = "dayTimeline.categoryTheme"
    static let backgroundChoiceKey = "dayTimeline.appBackground"

    static var selectedCategoryTheme: CategoryTheme {
        CategoryTheme.resolved(
            rawValue: UserDefaults.standard.string(forKey: categoryThemeKey)
        )
    }
}
```

`CategoryTheme.color(forPresetRole:)` returns `nil` for non-preset names. `AppBackgroundChoice.tintColor` returns `nil` only for Follow System and a parsed `Color` for every named choice.

- [ ] **Step 4: Register the production file in the app target**

Add `CustomAppearance.swift` to the Shared/Models group and the DayTimeline Sources build phase in `DayTimeline.xcodeproj/project.pbxproj`. Tests remain standalone and are not added to the app target.

- [ ] **Step 5: Run the test to verify GREEN**

Run:

```bash
xcrun swiftc Shared/Models/CustomAppearance.swift Tests/CustomAppearanceTests.swift -o /tmp/CustomAppearanceTests
/tmp/CustomAppearanceTests
```

Expected: both commands exit 0 with no assertion failure.

---

### Task 2: Route Category rendering and color pickers through the selected theme

**Files:**
- Modify: `Views/TimelineBlockView.swift:163-199`
- Modify: `Views/LifeCategoryManagerView.swift:248-265, 885-902`
- Modify: `Views/DeadlineCategoryManagerView.swift:252-269, 855-872`
- Modify: `Tests/CustomAppearanceTests.swift`

**Interfaces:**
- Consumes: `CustomAppearancePreferences.selectedCategoryTheme`, `CategoryTheme.presetRoles`, and `CategoryTheme.color(forPresetRole:)` from Task 1.
- Produces: `CategoryColor.color(for:theme:) -> Color` for deterministic testing and `CategoryColor.color(for:) -> Color` for existing call sites.
- Produces: both manager pickers display the ten underlying preset roles using the active theme while continuing to store role strings.

- [ ] **Step 1: Extend the failing test for rendering behavior**

Compile `TimelineBlockView.swift` together with its required sources is unnecessarily broad, so add pure model assertions first: Default mapped RGB values equal the current ten preset RGB values, every named role resolves under every theme, and both `mappedHex(forPresetRole: "custom:#123456")` and `mappedHex(forPresetRole: "removed")` return `nil`. The `nil` result is the exact signal `CategoryColor` uses to leave custom values on the existing custom-HEX path.

- [ ] **Step 2: Run the appearance test to verify RED**

Run the Task 1 compile-and-execute commands. Expected: FAIL because the new bypass assertions or APIs are not implemented.

- [ ] **Step 3: Update the rendering gateway**

Change `CategoryColor` so custom values are checked first, then the selected theme is used for the ten preset roles, then legacy non-picker names (`brown`, `cyan`, `indigo`, `mint`, `red`) keep their current rendering, and unknown names remain gray:

```swift
static func color(
    for colorName: String,
    theme: CategoryTheme = CustomAppearancePreferences.selectedCategoryTheme
) -> Color {
    if let customColor = CategoryCustomColor.color(from: colorName) {
        return customColor
    }
    if let themedColor = theme.color(forPresetRole: colorName) {
        return themedColor
    }
    return legacyColor(for: colorName) ?? .gray
}
```

This keeps every existing call site theme-aware without rewriting Category or Session rows.

- [ ] **Step 4: Remove duplicated preset arrays from both managers**

Replace each manager's ten-item `colorOptions` with `CategoryTheme.presetRoles`. Keep parent-derived `custom:` palettes unchanged. Because each swatch still uses the role as its `ForEach` value and assigns `draftColorName = colorName`, saving a category continues to persist the Default role even while a different theme is visible.

- [ ] **Step 5: Run appearance tests and compile both manager paths**

Run `/tmp/CustomAppearanceTests`, then build the macOS target. Expected: tests pass and the build exits 0.

---

### Task 3: Add Custom Appearance settings and reusable app background

**Files:**
- Create: `Views/CustomAppearanceView.swift`
- Modify: `Views/SettingsView.swift:10-135`
- Modify: `Views/RootView.swift:12-115, 350-372`
- Modify: `Views/LifeCategoryManagerView.swift`
- Modify: `Views/DeadlineCategoryManagerView.swift`
- Modify: `Views/AddScheduledEventView.swift`
- Modify: `Views/AddActualSessionView.swift`
- Modify: `Views/EditScheduledEventView.swift`
- Modify: `Views/EditActualSessionView.swift`
- Modify: `Views/AddItemView.swift`
- Modify: `Views/EditDeadlineView.swift`
- Modify: `Views/PersonalTaskAddView.swift`
- Modify: `Views/PersonalTaskEditView.swift`
- Modify: `Views/TimerSetupView.swift`
- Modify: `DayTimelineApp.swift:37-78`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `CategoryTheme`, `AppBackgroundChoice`, and preference keys from Task 1.
- Produces: `CustomAppearanceView` with `@AppStorage` bindings for both stable raw identifiers.
- Produces: `AppBackgroundModifier` and `View.appBackground(_:)` that place `choice.tintColor.opacity(0.30)` over the native background and ignore safe areas.
- Produces: root observation of `dayTimeline.categoryTheme` and `dayTimeline.appBackground`, forcing immediate redraw when either preference changes.

- [ ] **Step 1: Add the Custom Appearance screen**

Build a `Form` with two sections. `Category Theme` uses a single-selection row per theme, shows its name plus all ten circular swatches, and writes the theme raw value. `App Background` shows Follow System plus six larger swatches and writes the background raw value. Selected rows show `checkmark.circle.fill`; add accessibility labels that include the option name.

Use the approved names and preserve the existing English Settings copy style:

```swift
@AppStorage(CustomAppearancePreferences.categoryThemeKey)
private var categoryThemeRawValue = CategoryTheme.default.rawValue

@AppStorage(CustomAppearancePreferences.backgroundChoiceKey)
private var backgroundChoiceRawValue = AppBackgroundChoice.system.rawValue
```

- [ ] **Step 2: Add the Settings entry and presentation**

Add a `Custom Appearance` button with `paintpalette` inside the existing Appearance section and present `CustomAppearanceView` in a `NavigationStack` sheet. Keep the existing segmented system/light/dark Picker in the same section and do not couple either stored value to it.

- [ ] **Step 3: Add and apply the reusable background modifier**

Implement the modifier as a native background plus optional tint layer:

```swift
struct AppBackgroundModifier: ViewModifier {
    let choice: AppBackgroundChoice

    func body(content: Content) -> some View {
        content.background {
            ZStack {
                nativeSystemBackground
                if let tint = choice.tintColor {
                    tint.opacity(0.30)
                }
            }
            .ignoresSafeArea()
        }
    }

    private var nativeSystemBackground: Color {
        #if os(iOS)
        Color(uiColor: .systemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}
```

Import UIKit on iOS and AppKit on macOS for those native colors. Apply the modifier to the `RootView` TabView, the root sheet container, `SettingsView`, the two Category manager roots, and `CustomAppearanceView`. Also apply the no-argument preference-reading form of the modifier to the root container in `AddScheduledEventView`, `AddActualSessionView`, `EditScheduledEventView`, `EditActualSessionView`, `AddItemView`, `EditDeadlineView`, `PersonalTaskAddView`, `PersonalTaskEditView`, and `TimerSetupView`, so editors presented from nested timeline/task sheets receive the same tint. Leave row/card/material surfaces intact.

- [ ] **Step 4: Observe preferences at the root for immediate updates**

Add `@AppStorage` properties to `RootView` for the theme and background raw identifiers, derive safe enum values with fallback, apply the background choice, and include the theme raw value in view invalidation without changing navigation state. Keep `DayTimelineApp` responsible only for the independent color-scheme preference.

- [ ] **Step 5: Register the new view and build**

Add `CustomAppearanceView.swift` to the Views group and DayTimeline Sources phase. Build macOS and iOS; expected: both compile with no availability errors.

---

### Task 4: Separate Actual and Scheduled Session treatment

**Files:**
- Modify: `Shared/Models/TimelineBlockPresentationPolicy.swift:24-26`
- Modify: `Tests/TimelineBlockPresentationPolicyTests.swift:17-23`
- Modify: `Views/TimelineBlockView.swift:92-101`
- Modify: `Views/WeekTimelineView.swift:2065-2074`
- Modify: `Views/CustomTimelinePlaceholderView.swift:1117-1127, 1145-1147`

**Interfaces:**
- Produces: `TimelineBlockPresentationPolicy.backgroundOpacity(isActual:)` returning exactly `0.56` for Actual and `0.35` for Scheduled.
- Consumes: the same policy in day, week, and custom timeline blocks.
- Preserves: each block's solid left Category strip and existing start-marker/state overlays.

- [ ] **Step 1: Update the test first**

Change the two opacity assertions to:

```swift
assert(TimelineBlockPresentationPolicy.backgroundOpacity(isActual: false) == 0.35)
assert(TimelineBlockPresentationPolicy.backgroundOpacity(isActual: true) == 0.56)
```

- [ ] **Step 2: Run the test to verify RED**

Run:

```bash
xcrun swiftc Shared/Models/TimelineBlockPresentationPolicy.swift Tests/TimelineBlockPresentationPolicyTests.swift -o /tmp/TimelineBlockPresentationPolicyTests
/tmp/TimelineBlockPresentationPolicyTests
```

Expected: assertion failure because production still returns `0.22` and `0.28`.

- [ ] **Step 3: Update the centralized policy and custom timeline**

Return `isActual ? 0.56 : 0.35` from the centralized policy. Keep the custom timeline on the same centralized rule:

```swift
TimelineBlockPresentationPolicy.backgroundOpacity(
    isActual: item.kind == .actualSession || item.kind == .runningTimer
)
```

This gives running timers the Actual treatment and Scheduled events the Scheduled treatment.

- [ ] **Step 4: Confine Scheduled dashed outlines to the content region**

In day and week blocks, place the dashed rounded-rectangle overlay on the content container after the 7-point Category strip, not on the outer HStack. In the custom-date block, add the same 7-point Category strip and wrap only its content VStack with the Scheduled dashed overlay. Use the existing Category color, corner radius, and dash rhythm; do not change the day view's solid start marker.

- [ ] **Step 5: Run the policy test and static outline scan**

Run the compile-and-execute commands again; expected: exit 0. Then run:

```bash
rg -n 'dash:|StrokeStyle.*dash' Views/TimelineBlockView.swift Views/WeekTimelineView.swift Views/CustomTimelinePlaceholderView.swift
```

Expected: exactly one Scheduled content-region dashed-outline implementation in each of the day, week, and custom-date block views; none encloses its leading Category strip.

---

### Task 5: Expose the selected tint through every Calendar canvas

**Files:**
- Modify: `Views/TimelineRootView.swift`
- Modify: `Views/WeekTimelineView.swift:1158-1162`
- Modify: `Views/CustomTimelinePlaceholderView.swift:495-501`
- Modify: `Views/CustomWeekComparisonView.swift:480-486`

**Interfaces:**
- Consumes: `View.appBackground()` and `CustomAppearancePreferences.backgroundChoiceKey` from Task 3.
- Produces: a Calendar root whose selected App Background tint remains visible through Day, Week, Month, Year, custom-date, and custom-week canvases.
- Preserves: grid lines, headers, material cards, Session blocks, controls, toolbars, and label contrast.

- [ ] **Step 1: Apply the stored app background at the Calendar root**

Add `.appBackground()` to the outer `TimelineRootView` container after its `GeometryReader`. This makes Calendar appearance independently refresh from the same device-local preference used by the rest of the app.

- [ ] **Step 2: Remove opaque canvas fills that hide the tint**

Remove the plain `.background(.background)` fill from the Week day column, custom-date day column, and custom-week day cell. Do not remove their grid-line overlays or the `.thinMaterial` backgrounds on headers and Year month cards.

- [ ] **Step 3: Run a focused static ownership check**

Run:

```bash
rg -n '\.background\(\.background\)' Views/WeekTimelineView.swift Views/CustomTimelinePlaceholderView.swift Views/CustomWeekComparisonView.swift
rg -n '\.appBackground\(\)' Views/TimelineRootView.swift
```

Expected: no opaque `.background(.background)` remains on those calendar canvas cells, and `TimelineRootView` owns one stored app-background application. Inspect any unrelated match before changing it.

---

### Task 6: Full verification and visual acceptance

**Files:**
- Modify only if verification exposes a defect in files already listed above.

**Interfaces:**
- Consumes every interface from Tasks 1-4.
- Produces a verified macOS/iOS implementation with device-local appearance preferences and unchanged persisted calendar data.

- [ ] **Step 1: Run all focused tests**

Run:

```bash
xcrun swiftc Shared/Models/CustomAppearance.swift Tests/CustomAppearanceTests.swift -o /tmp/CustomAppearanceTests
/tmp/CustomAppearanceTests
xcrun swiftc Shared/Models/TimelineBlockPresentationPolicy.swift Tests/TimelineBlockPresentationPolicyTests.swift -o /tmp/TimelineBlockPresentationPolicyTests
/tmp/TimelineBlockPresentationPolicyTests
xcrun swiftc Shared/Models/AppAppearance.swift Tests/AppAppearanceTests.swift -o /tmp/AppAppearanceTests
/tmp/AppAppearanceTests
```

Expected: all compile and execute with status 0.

- [ ] **Step 2: Build macOS and iOS**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug -destination 'generic/platform=macOS' -derivedDataPath /tmp/DayTimelineAppearanceMac CODE_SIGNING_ALLOWED=NO build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath /tmp/DayTimelineAppearanceIOS CODE_SIGNING_ALLOWED=NO build
```

Expected: both builds exit 0.

- [ ] **Step 3: Verify persistence compatibility**

Launch with an existing data store, switch through all four themes, and switch back to Default. Confirm existing named Categories return to their original colors, custom HEX Categories never change, no Category/Session rows are rewritten, and invalid preference raw values display Default/Follow System.

- [ ] **Step 4: Visual acceptance in light and dark mode**

Inspect all four themes and all seven backgrounds on macOS and iOS across Calendar day/week/month/year/custom views, Settings, both Category managers, and one editor sheet. Confirm the background tint is visible but native controls remain readable, Actual blocks are more solid than Scheduled blocks, each Scheduled dashed outline begins to the right of its solid Category strip, and every left Category strip remains outside the dashed outline.
