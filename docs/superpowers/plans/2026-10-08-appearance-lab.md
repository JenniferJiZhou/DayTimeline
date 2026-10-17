# Appearance Lab Implementation Plan

**Goal:** An isolated calendar design workspace initialized from the user's actual palette, with tunable wet-pigment backgrounds.

**Architecture:** Value snapshots and Lab-only storage feed a separate calendar renderer. The production app supplies read-only calendar data; Settings presents the Lab. All experiment controls write only to the Lab draft.

**Tech Stack:** SwiftUI, Foundation, existing SwiftData queries; iOS 17/macOS 14.

**Spec:** ../specs/2026-10-08-appearance-lab-design.md

## Constraints and review focus

Preserve dirty user files. No new dependencies, production writes, random textures, animated shaders, or event mutations. Verify reopening/import behavior, no-category and empty-day states, week horizontal scrolling on small screens, midnight/full-day masks, and production preference isolation.

## Steps

- [x] Add `Shared/Models/AppearanceLabDraft.swift`: Codable value snapshots, per-background settings and explicit storage using only a Lab key. Test round-trip, production keys unchanged, invalid payloads.
- [x] Add `Views/WatercolorField.swift`: six stable organic blooms in one Canvas blur layer, opaque base, clipping, accessibility fallback.
- [x] Add `Views/AppearanceLabView.swift` and `Views/AppearanceLabCalendar.swift`: entry, import, palette, controls, read-only day/week snapshots and matching background/Now coordinates.
- [x] Add Settings entry and Xcode source membership. Build both platforms, render an isolated macOS preview, review changes and report limitations.

## Execution notes

User's “好的” approves proceeding with the Calendar Timeline phase. Implement inline. Existing production edits stay in place and are not included in Lab changes. The user's isolation request is implemented as a separate UI and storage boundary, without copying or forking their database.

## Verified 2026-10-08

- macOS Debug and generic iOS Simulator Debug builds passed with signing disabled and separate `/tmp/DayTimelineAppearanceLab*` derived-data directories.
- `AppearanceLabDraftTests` passed: round trip, category/parent IDs and assigned colors, independent per-background settings, production keys unchanged, malformed/unsupported storage, zero intensity.
- `AppearanceLabRenderingTests` passed when linked against the Debug module: native system base and all fixed base colors preserved at zero intensity, selected temporal surfaces preserved.
- Rendered and inspected macOS day/week with a separate executable, in-memory SwiftData and preview-only preferences, without launching the production App initializer. Fixed macOS segmented-picker labels, pinned date headers and crossing-Now text contrast. Previews: `/tmp/AppearanceLabPreview.png`, `/tmp/AppearanceLabWeekPreview.png` (example events, not user data).
- Independent read-only review found no production-write path; its native-system-background finding was fixed and covered by the rendering tests. Unrelated pre-existing edits were not changed.
- Not measured: physical-device frame rates, iOS runtime UI, VoiceOver navigation, or full manual import/reopen interaction. No production app deployment. This delivers the isolated calendar foundation, not the entire app-wide redesign.
