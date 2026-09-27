# Session Surface Styles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add background-adaptive Session opacity and an optional static Ember surface that renders Actual Sessions brightly and Planned Sessions softly while preserving the Clean style.

**Architecture:** Keep persistence, opacity lookup, deterministic texture parameters, size reduction, and contrast decisions in testable appearance/presentation models. Render those decisions through one reusable SwiftUI `SessionBlockSurface`, then use that surface from Day, Week, and Custom Date full blocks while leaving the Planned outline independent.

**Tech Stack:** Swift 5, SwiftUI, Foundation, CoreGraphics, AppStorage, standalone Swift test executables, Xcode multi-platform build.

## Global Constraints

- `Clean` remains the default and fallback Session style.
- Follow System uses Actual `0.66` and Planned `0.45`.
- Maroon, Neon Navy, and Black Armor all use Actual `0.74` and Planned `0.53`.
- Bone White uses Actual `0.63` and Planned `0.42`.
- Demitasse uses Actual `0.70` and Planned `0.49`.
- Dark Soul uses Actual `0.71` and Planned `0.50`.
- Ember is static and deterministic; it must not introduce a timer or continuously animated shader.
- Planned Sessions retain the `1pt` dashed outer outline on top, right, and bottom only, with no left vertical segment beside the 7-point Category strip.
- Reduce Transparency and minimal-height blocks omit texture and broad glow without changing state distinction.
- Month, Year, dot, badge, and list presentations remain unchanged.
- No SwiftData or CloudKit schema changes and no third-party dependencies.
- This workspace is not a Git repository. Do not initialize Git; use the verification checkpoint at the end of each task instead of a commit.

---

## File Map

- Modify `Shared/Models/CustomAppearance.swift`: define `SessionSurfaceStyle`, expose RGB blending helpers, add the stable preference key, and make background RGB available.
- Modify `Shared/Models/TimelineBlockPresentationPolicy.swift`: own Session state, adaptive opacity, texture seed, layer-detail, and foreground-tone policies.
- Create `Views/SessionBlockSurface.swift`: render Clean and Ember surfaces from policy outputs.
- Modify `Views/CustomAppearanceView.swift`: add the Session Style selector and previews.
- Modify `Views/TimelineBlockView.swift`: move the shared background to `SessionBlockSurface` and preserve the Planned outline.
- Modify `Views/DayTimelineView.swift`: pass stable Session identifiers and optional resolved RGB values.
- Modify `Views/WeekTimelineView.swift`: replace the local flat background with the reusable surface.
- Modify `Views/CustomTimelinePlaceholderView.swift`: replace the local flat background with the reusable surface.
- Modify `Views/LinkTaskProjectChooserView.swift`: expose the RGB value of a linked Project's primary color for foreground contrast.
- Modify `DayTimeline.xcodeproj/project.pbxproj`: add `SessionBlockSurface.swift` to the app target.
- Modify `Tests/CustomAppearanceTests.swift`: cover style persistence/fallback and background RGB.
- Modify `Tests/TimelineBlockPresentationPolicyTests.swift`: cover the exact opacity matrix.
- Create `Tests/SessionSurfacePresentationTests.swift`: cover deterministic texture parameters, detail reduction, and foreground tone.

---

### Task 1: Persisted Style and Exact Adaptive Opacity

**Files:**
- Modify: `Shared/Models/CustomAppearance.swift`
- Modify: `Shared/Models/TimelineBlockPresentationPolicy.swift`
- Modify: `Tests/CustomAppearanceTests.swift`
- Modify: `Tests/TimelineBlockPresentationPolicyTests.swift`

**Interfaces:**
- Produces: `SessionSurfaceStyle.resolved(rawValue:) -> SessionSurfaceStyle`
- Produces: `CustomAppearancePreferences.sessionSurfaceStyleKey: String`
- Produces: `AppBackgroundChoice.rgb: RGBColor?`
- Produces: `SessionSurfaceState` with `.actual` and `.planned`
- Produces: `TimelineBlockPresentationPolicy.backgroundOpacity(state:background:) -> Double`

- [ ] **Step 1: Add failing preference and opacity assertions**

Append to `CustomAppearanceTests.main()`:

```swift
assert(SessionSurfaceStyle.allCases == [.clean, .ember])
assert(SessionSurfaceStyle.clean.rawValue == "clean")
assert(SessionSurfaceStyle.ember.rawValue == "ember")
assert(SessionSurfaceStyle.resolved(rawValue: nil) == .clean)
assert(SessionSurfaceStyle.resolved(rawValue: "removed") == .clean)
assert(AppBackgroundChoice.neonNavy.rgb == RGBColor(hex: "#131940"))
assert(AppBackgroundChoice.system.rgb == nil)
```

Replace the two old opacity assertions in `TimelineBlockPresentationPolicyTests.main()` with:

```swift
let expected: [(AppBackgroundChoice, Double, Double)] = [
    (.system, 0.66, 0.45),
    (.maroon, 0.74, 0.53),
    (.neonNavy, 0.74, 0.53),
    (.boneWhite, 0.63, 0.42),
    (.blackArmor, 0.74, 0.53),
    (.demitasse, 0.70, 0.49),
    (.darkSoul, 0.71, 0.50),
]

for (background, actual, planned) in expected {
    assert(
        TimelineBlockPresentationPolicy.backgroundOpacity(
            state: .actual,
            background: background
        ) == actual
    )
    assert(
        TimelineBlockPresentationPolicy.backgroundOpacity(
            state: .planned,
            background: background
        ) == planned
    )
    assert(actual > planned)
}

assert(
    TimelineBlockPresentationPolicy.backgroundOpacity(
        state: .actual,
        background: .maroon
    ) == TimelineBlockPresentationPolicy.backgroundOpacity(
        state: .actual,
        background: .neonNavy
    )
)
assert(
    TimelineBlockPresentationPolicy.backgroundOpacity(
        state: .planned,
        background: .neonNavy
    ) == TimelineBlockPresentationPolicy.backgroundOpacity(
        state: .planned,
        background: .blackArmor
    )
)
```

- [ ] **Step 2: Run the tests and verify the new APIs are missing**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineSessionStyleModuleCache \
  xcrun swiftc Shared/Models/CustomAppearance.swift \
  Tests/CustomAppearanceTests.swift -o /tmp/CustomAppearanceTests
```

Expected: compilation fails because `SessionSurfaceStyle`, `AppBackgroundChoice.rgb`, and the new policy signature do not exist.

- [ ] **Step 3: Add the style preference and background RGB**

Add to `CustomAppearance.swift`:

```swift
enum SessionSurfaceStyle: String, CaseIterable, Identifiable {
    case clean
    case ember

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .clean: "Clean"
        case .ember: "Ember"
        }
    }

    var detailText: String {
        switch self {
        case .clean: "Flat, quiet color blocks"
        case .ember: "Layered glow and subtle texture"
        }
    }

    static func resolved(rawValue: String?) -> SessionSurfaceStyle {
        rawValue.flatMap(SessionSurfaceStyle.init(rawValue:)) ?? .clean
    }
}
```

Add `var rgb: RGBColor? { hex.flatMap(RGBColor.init(hex:)) }` to `AppBackgroundChoice`, make `tintColor` use `rgb?.color`, and add:

```swift
static let sessionSurfaceStyleKey = "dayTimeline.sessionSurfaceStyle"

static var selectedSessionSurfaceStyle: SessionSurfaceStyle {
    SessionSurfaceStyle.resolved(
        rawValue: UserDefaults.standard.string(forKey: sessionSurfaceStyleKey)
    )
}
```

- [ ] **Step 4: Centralize the opacity matrix**

In `TimelineBlockPresentationPolicy.swift`, add:

```swift
enum SessionSurfaceState: Equatable {
    case actual
    case planned
}

static func backgroundOpacity(
    state: SessionSurfaceState,
    background: AppBackgroundChoice
) -> Double {
    switch background {
    case .system:
        state == .actual ? 0.66 : 0.45
    case .maroon, .neonNavy, .blackArmor:
        state == .actual ? 0.74 : 0.53
    case .boneWhite:
        state == .actual ? 0.63 : 0.42
    case .demitasse:
        state == .actual ? 0.70 : 0.49
    case .darkSoul:
        state == .actual ? 0.71 : 0.50
    }
}
```

Remove the old `backgroundOpacity(isActual:)` function so unconverted call sites fail loudly during later integration.

- [ ] **Step 5: Run both focused test executables**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineSessionStyleModuleCache \
  xcrun swiftc Shared/Models/CustomAppearance.swift \
  Tests/CustomAppearanceTests.swift -o /tmp/CustomAppearanceTests && \
  /tmp/CustomAppearanceTests

env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineSessionStyleModuleCache \
  xcrun swiftc Shared/Models/CustomAppearance.swift \
  Shared/Models/TimelineBlockPresentationPolicy.swift \
  Tests/TimelineBlockPresentationPolicyTests.swift \
  -o /tmp/TimelineBlockPresentationPolicyTests && \
  /tmp/TimelineBlockPresentationPolicyTests
```

Expected: both exit `0` with no assertion failure.

---

### Task 2: Deterministic Texture, Simplification, and Contrast Policy

**Files:**
- Modify: `Shared/Models/CustomAppearance.swift`
- Modify: `Shared/Models/TimelineBlockPresentationPolicy.swift`
- Create: `Tests/SessionSurfacePresentationTests.swift`

**Interfaces:**
- Consumes: `RGBColor`, `SessionSurfaceState`
- Produces: `SessionSurfaceDetail` with `.minimal`, `.gradient`, `.full`
- Produces: `SessionTextureParameters: Equatable`
- Produces: `SessionForegroundTone` with `.light`, `.dark`
- Produces: `TimelineBlockPresentationPolicy.surfaceDetail(forHeight:reduceTransparency:)`
- Produces: `TimelineBlockPresentationPolicy.textureHash(for:)`
- Produces: `TimelineBlockPresentationPolicy.textureParameters(for:)`
- Produces: `TimelineBlockPresentationPolicy.foregroundTone(categoryRGB:opacity:canvasRGB:)`

- [ ] **Step 1: Create the failing policy test executable**

Create `Tests/SessionSurfacePresentationTests.swift`:

```swift
import CoreGraphics
import Foundation

@main
enum SessionSurfacePresentationTests {
    static func main() {
        assert(
            TimelineBlockPresentationPolicy.surfaceDetail(
                forHeight: 18,
                reduceTransparency: false
            ) == .minimal
        )
        assert(
            TimelineBlockPresentationPolicy.surfaceDetail(
                forHeight: 40,
                reduceTransparency: false
            ) == .gradient
        )
        assert(
            TimelineBlockPresentationPolicy.surfaceDetail(
                forHeight: 76,
                reduceTransparency: false
            ) == .full
        )
        assert(
            TimelineBlockPresentationPolicy.surfaceDetail(
                forHeight: 120,
                reduceTransparency: true
            ) == .gradient
        )

        let first = TimelineBlockPresentationPolicy.textureParameters(for: "actual-123")
        let repeated = TimelineBlockPresentationPolicy.textureParameters(for: "actual-123")
        let different = TimelineBlockPresentationPolicy.textureParameters(for: "actual-456")
        assert(first == repeated)
        assert(first != different)
        assert((0...1).contains(first.primaryX))
        assert((0...1).contains(first.primaryY))
        assert((0...1).contains(first.secondaryX))
        assert((0...1).contains(first.secondaryY))

        let white = RGBColor(hex: "#FFFFFF")!
        let black = RGBColor(hex: "#000000")!
        assert(
            TimelineBlockPresentationPolicy.foregroundTone(
                categoryRGB: white,
                opacity: 1,
                canvasRGB: black
            ) == .dark
        )
        assert(
            TimelineBlockPresentationPolicy.foregroundTone(
                categoryRGB: black,
                opacity: 1,
                canvasRGB: white
            ) == .light
        )
    }
}
```

- [ ] **Step 2: Run the new test and verify missing policy types**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineSessionStyleModuleCache \
  xcrun swiftc Shared/Models/CustomAppearance.swift \
  Shared/Models/TimelineBlockPresentationPolicy.swift \
  Tests/SessionSurfacePresentationTests.swift \
  -o /tmp/SessionSurfacePresentationTests
```

Expected: compilation fails because the surface-detail, texture, and foreground APIs are absent.

- [ ] **Step 3: Add RGB compositing**

Add to `RGBColor`:

```swift
func composited(over background: RGBColor, opacity: Double) -> RGBColor {
    let alpha = min(max(opacity, 0), 1)
    return RGBColor(
        red: red * alpha + background.red * (1 - alpha),
        green: green * alpha + background.green * (1 - alpha),
        blue: blue * alpha + background.blue * (1 - alpha)
    )
}
```

- [ ] **Step 4: Add deterministic presentation policy**

Add the following public shapes to `TimelineBlockPresentationPolicy.swift`:

```swift
enum SessionSurfaceDetail: Equatable {
    case minimal
    case gradient
    case full
}

enum SessionForegroundTone: Equatable {
    case light
    case dark
}

struct SessionTextureParameters: Equatable {
    let primaryX: Double
    let primaryY: Double
    let secondaryX: Double
    let secondaryY: Double
    let grainPhase: Double
}
```

Implement size reduction with exact thresholds:

```swift
static func surfaceDetail(
    forHeight height: CGFloat,
    reduceTransparency: Bool
) -> SessionSurfaceDetail {
    if height < 28 { return .minimal }
    if reduceTransparency || height < 64 { return .gradient }
    return .full
}
```

Implement stable FNV-1a hashing in `textureHash(for:)`. Derive each parameter in `textureParameters(for:)` by taking non-overlapping 12-bit windows from that returned hash and dividing by `4095`. Do not use `Hasher`, because its seed is intentionally process-randomized.

```swift
static func textureHash(for identifier: String) -> UInt64 {
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in identifier.utf8 {
        hash ^= UInt64(byte)
        hash &*= 1_099_511_628_211
    }
    return hash
}

static func textureParameters(for identifier: String) -> SessionTextureParameters {
    let hash = textureHash(for: identifier)

    func unit(_ shift: UInt64) -> Double {
        Double((hash >> shift) & 0xFFF) / 4095
    }

    return SessionTextureParameters(
        primaryX: unit(0),
        primaryY: unit(12),
        secondaryX: unit(24),
        secondaryY: unit(36),
        grainPhase: unit(48)
    )
}
```

For foreground contrast, composite the Category RGB over the fixed canvas RGB when available; otherwise evaluate the Category RGB itself. Return `.dark` at relative luminance `>= 0.46`, `.light` below it.

- [ ] **Step 5: Run the new and existing presentation tests**

Run the compile command from Step 2 followed by `/tmp/SessionSurfacePresentationTests`, then rerun `TimelineBlockPresentationPolicyTests` from Task 1.

Expected: both executables exit `0`.

---

### Task 3: Reusable SwiftUI Surface and Settings Preview

**Files:**
- Create: `Views/SessionBlockSurface.swift`
- Modify: `Views/CustomAppearanceView.swift`
- Modify: `Views/LinkTaskProjectChooserView.swift`
- Modify: `DayTimeline.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: all Task 1 and Task 2 policies
- Produces: `SessionBlockSurface`
- Produces: `SessionBlockSurface.foregroundColor`
- Produces: `LinkedTaskDisplayMetadata.projectPrimaryTintRGB: RGBColor?`

- [ ] **Step 1: Extend linked Project metadata with RGB**

Add `var projectPrimaryTintRGB: RGBColor?` to `LinkedTaskDisplayMetadata`. Populate it beside `projectPrimaryTintColor` by normalizing the Project HEX to a leading `#` and parsing it with `RGBColor(hex:)`. Supply `nil` in the fallback initializer.

Verify there are no other direct metadata initializers:

```bash
rg -n "LinkedTaskDisplayMetadata\(" Views Shared --glob '*.swift'
```

Expected: only the two resolver-owned initialization sites require changes.

- [ ] **Step 2: Create `SessionBlockSurface`**

Create a SwiftUI view with this exact interface:

```swift
struct SessionBlockSurface: View {
    let categoryColor: Color
    let categoryRGB: RGBColor?
    let state: SessionSurfaceState
    let style: SessionSurfaceStyle
    let background: AppBackgroundChoice
    let stableIdentifier: String
    let height: CGFloat
    let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency
}
```

The owning block resolves its selected style and background from AppStorage and passes both values explicitly. This lets the settings preview force one row to Clean and the other to Ember. Resolve opacity, detail, and texture parameters once in `body`. Clip all fill layers with `RoundedRectangle(cornerRadius:style:.continuous)`.

For Clean, draw only `categoryColor.opacity(opacity)`.

For Ember, use a static `ZStack` containing:

```swift
RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    .fill(categoryColor.opacity(opacity))

LinearGradient(
    colors: state == .actual
        ? [categoryColor.opacity(0.58), categoryColor.opacity(0.18), .black.opacity(0.24)]
        : [categoryColor.opacity(0.28), categoryColor.opacity(0.08), .black.opacity(0.30)],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
)

RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    .strokeBorder(
        Color.white.opacity(state == .actual ? 0.24 : 0.11),
        lineWidth: 0.75
    )
```

When detail is `.full`, add two broad `RadialGradient` layers positioned from `SessionTextureParameters`, plus a `Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: true)` that draws 36 low-opacity grain marks. Generate grain positions with this deterministic local sequence, initialized from the FNV value for `stableIdentifier`:

```swift
var sequence = TimelineBlockPresentationPolicy.textureHash(for: stableIdentifier)
func nextUnit() -> Double {
    sequence = sequence &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Double(sequence >> 11) / Double(UInt64.max >> 11)
}

for _ in 0..<36 {
    let x = size.width * nextUnit()
    let y = size.height * nextUnit()
    let diameter = 0.7 + nextUnit() * 1.6
    context.fill(
        Path(ellipseIn: CGRect(x: x, y: y, width: diameter, height: diameter)),
        with: .color(.white.opacity((state == .actual ? 0.055 : 0.0275)))
    )
}
```

Expose `textureHash(for:) -> UInt64` from the policy and have `textureParameters(for:)` derive its windows from that function, so gradients and Canvas share one stable seed. Actual uses full layer opacity; Planned multiplies radial and grain opacity by `0.5`. When detail is `.gradient`, omit Canvas and radial layers. When detail is `.minimal`, omit every Ember overlay except the inner edge.

Expose a computed foreground color:

```swift
var foregroundColor: Color {
    guard let categoryRGB else { return .white }
    let opacity = TimelineBlockPresentationPolicy.backgroundOpacity(
        state: state,
        background: background
    )
    return TimelineBlockPresentationPolicy.foregroundTone(
        categoryRGB: categoryRGB,
        opacity: opacity,
        canvasRGB: background.rgb
    ) == .dark ? .black.opacity(0.88) : .white.opacity(0.94)
}
```

- [ ] **Step 3: Register the new source file in the Xcode project**

Add `SSB000000000000000000001 /* SessionBlockSurface.swift */` as the `PBXFileReference` under the `Views` group. Add `SSA000000000000000000001 /* SessionBlockSurface.swift in Sources */` as the `PBXBuildFile` and insert that build file into the DayTimeline app target's `PBXSourcesBuildPhase`. Do not add the renderer to widget or report extension targets.

Validate the project structure:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild -project DayTimeline.xcodeproj -list
```

Expected: the project and `DayTimeline` scheme are listed without a project parse error.

- [ ] **Step 4: Add the Session Style settings section**

Add an AppStorage property for `sessionSurfaceStyleKey`. Insert a **Session Style** section after Calendar Background. Render `Clean` and `Ember` as selectable button rows using `displayName`, `detailText`, a checkmark, and a two-block preview containing one Actual and one Planned sample.

The preview must call `SessionBlockSurface` with fixed identifiers (`"settings-actual"`, `"settings-planned"`) and fixed sample colors, so it exercises the real renderer rather than duplicating it:

```swift
HStack(spacing: 5) {
    SessionBlockSurface(
        categoryColor: Color(hexRGB: "#E9653F")!,
        categoryRGB: RGBColor(hex: "#E9653F"),
        state: .actual,
        style: style,
        background: selectedBackground,
        stableIdentifier: "settings-actual",
        height: 28,
        cornerRadius: 6
    )
    SessionBlockSurface(
        categoryColor: Color(hexRGB: "#2B7378")!,
        categoryRGB: RGBColor(hex: "#2B7378"),
        state: .planned,
        style: style,
        background: selectedBackground,
        stableIdentifier: "settings-planned",
        height: 28,
        cornerRadius: 6
    )
}
.frame(width: 82, height: 28)
```

- [ ] **Step 5: Parse the modified and new Swift files**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineSessionStyleModuleCache \
  xcrun swiftc -frontend -parse \
  Views/SessionBlockSurface.swift \
  Views/CustomAppearanceView.swift \
  Views/LinkTaskProjectChooserView.swift
```

Expected: exit `0`.

---

### Task 4: Day Timeline Integration

**Files:**
- Modify: `Views/TimelineBlockView.swift`
- Modify: `Views/DayTimelineView.swift`

**Interfaces:**
- Consumes: `SessionBlockSurface`
- Changes: `TimelineBlockView` gains `stableIdentifier: String` and `primaryRGBOverride: RGBColor?`

- [ ] **Step 1: Make stable identity and RGB explicit**

Add these required parameters to `TimelineBlockView`:

```swift
let stableIdentifier: String
let primaryRGBOverride: RGBColor?
```

Add AppStorage properties for `sessionSurfaceStyleKey` and `backgroundChoiceKey` to `TimelineBlockView`, resolve them through `SessionSurfaceStyle.resolved(rawValue:)` and `AppBackgroundChoice.resolved(rawValue:)`, and pass the resolved values to the surface.

Resolve `categoryRGB` from `primaryRGBOverride` first, then from a new `CategoryColor.rgb(for:theme:)` helper. Implement it with the same order as `color(for:theme:)`: parse `custom:#RRGGBB`; use `theme.mappedHex(forPresetRole:)` for the ten preset roles; use this exact fallback table for legacy roles; return `nil` for an unknown value.

```swift
private static let legacyRGB: [String: RGBColor] = [
    "brown": RGBColor(hex: "#A2845E")!,
    "cyan": RGBColor(hex: "#32ADE6")!,
    "indigo": RGBColor(hex: "#5856D6")!,
    "mint": RGBColor(hex: "#00C7BE")!,
    "red": RGBColor(red: 0.95, green: 0.38, blue: 0.33),
]
```

- [ ] **Step 2: Replace the flat Day background**

Replace the private `background` RoundedRectangle with:

```swift
SessionBlockSurface(
    categoryColor: categoryColor,
    categoryRGB: categoryRGB,
    state: kind == .actual ? .actual : .planned,
    style: selectedSessionSurfaceStyle,
    background: selectedBackgroundChoice,
    stableIdentifier: stableIdentifier,
    height: resolvedHeight,
    cornerRadius: 8
)
```

Apply `surface.foregroundColor` to the Session content. Keep the 7-point solid leading Category strip, running-timer start marker, hit testing, clipping, and the existing open-left Planned outline. For Ember Planned blocks, reduce outline color opacity from `0.9` to `0.58`; Clean remains `0.9`.

- [ ] **Step 3: Pass Day identifiers and override RGB values**

At every `TimelineBlockView` call in `DayTimelineView.swift`, pass:

```swift
stableIdentifier: layoutItem.displayItem.id,
primaryRGBOverride: linkedMetadata?.isProject == true
    ? linkedMetadata?.projectPrimaryTintRGB
    : nil,
```

The comparison call uses the same `displayItem.id` and `nil` override.

- [ ] **Step 4: Verify no Day call site is missing the new arguments**

Run:

```bash
rg -n "TimelineBlockView\(" Views --glob '*.swift'
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineSessionStyleModuleCache \
  xcrun swiftc -frontend -parse Views/TimelineBlockView.swift Views/DayTimelineView.swift
```

Expected: all calls are in `DayTimelineView.swift`, each has `stableIdentifier` and `primaryRGBOverride`, and parsing exits `0`.

---

### Task 5: Week and Custom Date Timeline Integration

**Files:**
- Modify: `Views/WeekTimelineView.swift`
- Modify: `Views/CustomTimelinePlaceholderView.swift`

**Interfaces:**
- Consumes: `SessionBlockSurface`, `WeekTimelineItem.id`, `CustomDateTimelineItem.id`
- Preserves: `ScheduledSessionOutlineShape`

- [ ] **Step 1: Replace the Week block's local flat background**

Inside `WeekColumnTimelineBlock`, replace `blockBackground` with `SessionBlockSurface` using:

```swift
state: item.kind == .actual ? .actual : .planned
style: selectedSessionSurfaceStyle
background: selectedBackgroundChoice
stableIdentifier: item.id
height: positionedItem.height
cornerRadius: 7
```

Add AppStorage properties for both selected raw values, resolve them with the model fallback functions, and pass them to the surface. Pass the linked Project RGB override when present, otherwise use `CategoryColor.rgb(for: item.category.colorName)`. Apply the surface foreground to content. Keep the parent Category strip, button behavior, clip, and open-left outline unchanged except for the Ember Planned outline opacity rule from Task 4.

- [ ] **Step 2: Replace the Custom Date block's local flat background**

Add `var availableHeight: CGFloat` to `CustomDateTimelineBlock`. At its only call site, calculate `let blockHeight = max(layoutItem.height * layoutScale, 24)`, pass `availableHeight: blockHeight`, and reuse `blockHeight` in `.frame(height:)`. Inside the block, add the same two AppStorage properties and construct the surface as follows:

```swift
SessionBlockSurface(
    categoryColor: categoryColor,
    categoryRGB: linkedDisplayMetadata?.isProject == true
        ? linkedDisplayMetadata?.projectPrimaryTintRGB
        : CategoryColor.rgb(for: item.category.colorName),
    state: item.kind == .scheduledEvent ? .planned : .actual,
    style: selectedSessionSurfaceStyle,
    background: selectedBackgroundChoice,
    stableIdentifier: item.id,
    height: availableHeight,
    cornerRadius: 7
)
```

Keep the running timer Actual treatment and the current Planned open-left outline.

- [ ] **Step 3: Confirm compact Custom Week entries remain unchanged**

Inspect `CustomWeekComparisonView` and confirm its timed items remain dots or compact text rows rather than full colored Session blocks. Do not add `SessionBlockSurface`, AppStorage, opacity, texture, or glow code to this file. Preserve its current Category dots, all-day pills, list layout, and tap behavior along with Month, Year, and quick-list rows.

- [ ] **Step 4: Remove every old adaptive Session fill call**

Run:

```bash
rg -n "backgroundOpacity\(|private var blockBackground" \
  Views/TimelineBlockView.swift \
  Views/WeekTimelineView.swift \
  Views/CustomTimelinePlaceholderView.swift
```

Expected: opacity resolution appears only inside `SessionBlockSurface`; no timeline block retains its old local `Color.opacity(...)` background.

- [ ] **Step 5: Parse all integrated views**

Run:

```bash
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  CLANG_MODULE_CACHE_PATH=/tmp/DayTimelineSessionStyleModuleCache \
  xcrun swiftc -frontend -parse \
  Views/SessionBlockSurface.swift \
  Views/TimelineBlockView.swift \
  Views/DayTimelineView.swift \
  Views/WeekTimelineView.swift \
  Views/CustomTimelinePlaceholderView.swift \
  Views/CustomWeekComparisonView.swift
```

Expected: exit `0`.

---

### Task 6: Regression, Builds, and Visual Acceptance

**Files:**
- Verify: all files changed in Tasks 1–5
- Verify: `Tests/*.swift`

**Interfaces:**
- Consumes: completed implementation
- Produces: evidence that the feature compiles and meets the approved specification

- [ ] **Step 1: Run all standalone test executables**

Compile and execute:

```bash
Shared/Models/AppAppearance.swift + Tests/AppAppearanceTests.swift
Shared/Models/CustomAppearance.swift + Tests/CustomAppearanceTests.swift
Shared/Models/LifeCategory.swift + Tests/LifeCategoryHierarchyPolicyTests.swift
Shared/Models/CustomAppearance.swift + Shared/Models/TimelineBlockPresentationPolicy.swift + Tests/TimelineBlockPresentationPolicyTests.swift
Shared/Models/CustomAppearance.swift + Shared/Models/TimelineBlockPresentationPolicy.swift + Tests/SessionSurfacePresentationTests.swift
Shared/Utils/TimelineLayout.swift + Tests/TimelineInteractionPolicyTests.swift
```

Use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` and a task-specific `CLANG_MODULE_CACHE_PATH`. Expected: all six executables exit `0`.

- [ ] **Step 2: Run static scope checks**

Run:

```bash
test "$(rg -n 'SessionBlockSurface\(' Views | wc -l | tr -d ' ')" -ge 4
test "$(rg -n 'lineWidth: 1, dash: \[5, 3\]' \
  Views/TimelineBlockView.swift \
  Views/WeekTimelineView.swift \
  Views/CustomTimelinePlaceholderView.swift | wc -l | tr -d ' ')" = "3"
rg -n "Session Style|Clean|Ember" Views/CustomAppearanceView.swift
rg -n "0\.74|0\.53|0\.63|0\.42|0\.70|0\.49|0\.71|0\.50" \
  Shared/Models/TimelineBlockPresentationPolicy.swift
```

Expected: every command exits `0`; the renderer appears at all full-block sites, all three Planned outline sites remain, and the exact matrix is present.

- [ ] **Step 3: Build macOS**

Run outside the restricted sandbox if Xcode macro services are blocked:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild -quiet -project DayTimeline.xcodeproj -scheme DayTimeline \
  -configuration Debug -destination 'generic/platform=macOS' \
  -derivedDataPath /tmp/DayTimelineSessionSurfaceMac \
  CODE_SIGNING_ALLOWED=NO build
```

Expected: exit `0` and no `BUILD FAILED` marker.

- [ ] **Step 4: Build iOS Simulator**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild -quiet -project DayTimeline.xcodeproj -scheme DayTimeline \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/DayTimelineSessionSurfaceIOS \
  CODE_SIGNING_ALLOWED=NO build
```

Expected: exit `0` and no `BUILD FAILED` marker.

- [ ] **Step 5: Perform visual acceptance on representative combinations**

Inspect Day, Week, and Custom Date with:

- Clean + Follow System
- Clean + Neon Navy
- Ember + Maroon
- Ember + Neon Navy
- Ember + Black Armor
- Ember + Bone White

For each combination, confirm Actual is brighter/more solid than Planned, Planned remains hazier with the open-left dashed outline, text remains readable, short blocks simplify cleanly, the left Category strip remains solid, and scrolling does not move texture positions.

- [ ] **Step 6: Verify untouched scopes**

Open Month, Year, Tasks, Timer, Stats, and Settings outside Custom Appearance. Confirm Month/Year compact indicators are unchanged, non-Calendar pages retain system backgrounds, and switching from Ember to Clean immediately restores flat Session blocks without altering saved calendar data.
