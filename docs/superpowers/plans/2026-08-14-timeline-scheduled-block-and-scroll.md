# Timeline Scheduled Block and Scroll Position Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make planned blocks clearer and preserve the current timeline viewport while navigating between days or weeks.

**Architecture:** Carry the persisted parent category color into the lightweight `LifeCategory` value, then let the shared Day block and Week column block independently render the same visual hierarchy. Preserve viewport position by keeping the existing scroll views alive and removing date/week-driven default-position resets; retain explicit initial and Now scrolling.

**Tech Stack:** SwiftUI, SwiftData, Xcode 26, iOS 17+, macOS 14+

## Global Constraints

- Normal Day and Week timeline views only.
- Scheduled blocks contain no visible `Scheduled` status line.
- No vertical scroll animation during date/week navigation.
- Existing initial-position and Now behavior remains.
- No new dependencies and no unrelated refactor.

---

### Task 1: Parent category color metadata

**Files:**
- Modify: `Shared/Models/LifeCategory.swift`
- Modify: `Shared/Stores/CalendarStore.swift`

**Interfaces:**
- Produces: `LifeCategory.parentColorName: String?`
- Consumes: `PersistedLifeCategory.parentId` and parent `colorName`

- [ ] Add optional parent color metadata with a nil default so current call sites and old decoded values remain compatible.
- [ ] Populate it while flattening persisted categories; populate seeded defaults from the seed parent relationship.
- [ ] Search all explicit `LifeCategory` constructors and confirm they compile with the defaulted property.

### Task 2: Day and Week block presentation

**Files:**
- Modify: `Views/TimelineBlockView.swift`
- Modify: `Views/WeekTimelineView.swift`

**Interfaces:**
- Consumes: `LifeCategory.parentColorName`
- Produces: a 5-point parent-color leading rail; stronger scheduled background/border; adaptive 1–3 line titles; location in place of Scheduled status.

- [ ] Update the shared Day block rail to parent color with own-color fallback and a constant 5-point width.
- [ ] Increase scheduled background opacity and dashed-border width without changing Actual styling.
- [ ] Add `locationName` to `WeekTimelineItem` and map it from scheduled and actual data.
- [ ] Rebuild the Week column block content so height thresholds preserve time first, allow title line limits of 1/2/3, show location only with sufficient room, and never render `Scheduled`.
- [ ] Apply the same parent-color rail and scheduled styling to Week blocks.

### Task 3: Preserve timeline viewport during navigation

**Files:**
- Modify: `Views/DayTimelineView.swift`
- Modify: `Views/WeekTimelineView.swift`

**Interfaces:**
- Preserves: the native vertical `ScrollView` content offset across data-only date/week changes.
- Retains: first appearance default scrolling and explicit Now requests.

- [ ] Remove the Day `displayedDate` handler's default-position scroll while retaining unrelated per-day UI-state resets.
- [ ] Ensure Day navigation only changes the bound date; Now remains the sole navigation path that explicitly scrolls to current time.
- [ ] Remove the Week `days` change handler's default-position scroll; keep `onAppear` and `scrollRequest` behavior.
- [ ] Disable unintended vertical animation during day/week data replacement.

### Task 4: Verification

**Files:**
- Verify only; no source creation expected.

**Interfaces:**
- Produces: build evidence for both app platforms.

- [ ] Confirm source contains parent rail, adaptive title, location, stronger Scheduled styling, and no date/week-driven reset.
- [ ] Build the macOS scheme with a temporary DerivedData directory and require exit status 0.
- [ ] Build the iOS Simulator scheme with a temporary DerivedData directory and require exit status 0.
- [ ] Report that interactive scroll-position and appearance acceptance remains for the user to verify in Xcode.
