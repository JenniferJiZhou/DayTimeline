# Scheduled Event Duplicate Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Scheduled Event Duplicate action that opens the existing editor as a new event and converts a selected repeating occurrence into one non-repeating event.

**Architecture:** Extend `EditScheduledEventView` with the same create-as-duplicate mode already used by `EditActualSessionView`. `TimelineItemDetailView` owns a lightweight presentation draft containing the source event and selected occurrence context, then presents the editor without mutating storage until Save.

**Tech Stack:** Swift 5, SwiftUI, SwiftData, existing `CalendarStore`, Xcode multi-platform project.

## Global Constraints

- Do not change SwiftData or CloudKit schemas.
- Do not modify the source Scheduled Event before Save.
- A repeating occurrence duplicates as one event with `Repeat: None`.
- Preserve title, category, concrete start/end, all-day state, location, note, and linked task/project.
- Hide Delete and recurrence-scope dialogs in duplicate mode.
- The project has no XCTest target and is not a Git repository; verify with builds and focused manual acceptance instead of test or commit steps.

---

### Task 1: Add create-as-duplicate mode to the Scheduled Event editor

**Files:**
- Modify: `Views/EditScheduledEventView.swift:3-210`
- Modify: `Views/EditScheduledEventView.swift:285-410`

**Interfaces:**
- Consumes: `ScheduledEvent`, optional `ScheduledOccurrenceContext`, `CalendarStore.addScheduledEvent(_:)`.
- Produces: `EditScheduledEventView.init(store:event:occurrenceContext:createsDuplicate:)` where `createsDuplicate` defaults to `false`.

- [ ] **Step 1: Record the pre-change acceptance failure**

Run:

```bash
rg -n "createsDuplicate|addScheduledEvent" Views/EditScheduledEventView.swift
```

Expected: no duplicate-mode property and no `addScheduledEvent` save branch are present.

- [ ] **Step 2: Add duplicate-mode identity and initialization**

Add a stored flag and extend the initializer:

```swift
private let createsDuplicate: Bool

init(
    store: CalendarStore,
    event: ScheduledEvent,
    occurrenceContext: ScheduledOccurrenceContext? = nil,
    createsDuplicate: Bool = false
) {
    self.store = store
    self.createsDuplicate = createsDuplicate
    eventID = createsDuplicate ? UUID() : event.id
    self.occurrenceContext = occurrenceContext
    isOpenedFromRepeatingOccurrence =
        !createsDuplicate && event.repeatRule.isRepeating && occurrenceContext != nil

    _startTime = State(initialValue: occurrenceContext?.startTime ?? event.startTime)
    _endTime = State(initialValue: occurrenceContext?.endTime ?? event.endTime)
    _repeatRule = State(initialValue: createsDuplicate ? .none : event.repeatRule)
    _repeatEndDate = State(initialValue: createsDuplicate ? nil : event.repeatEndDate)
    _excludedOccurrenceStartTimes = State(
        initialValue: createsDuplicate ? [] : event.excludedOccurrenceStartTimes
    )
    // Keep the existing initialization for title, category, all-day,
    // location, note, custom recurrence values, and linked item fields.
}
```

Keep custom recurrence state populated from the source because it is harmless while `repeatRule == .none` and preserves the editor's existing invariants.

- [ ] **Step 3: Hide destructive UI and save the new event**

Wrap the Delete toolbar item:

```swift
if !createsDuplicate {
    ToolbarItem(placement: .destructiveAction) {
        Button("Delete", role: .destructive) {
            isShowingDeleteConfirmation = true
        }
    }
}
```

Update direct saving:

```swift
private func saveDirectly() {
    guard let event = editedEvent(
        id: eventID,
        repeatEndDate: createsDuplicate ? nil : repeatEndDate,
        excludedOccurrenceStartTimes: createsDuplicate ? [] : excludedOccurrenceStartTimes
    ) else {
        return
    }

    if createsDuplicate {
        store.addScheduledEvent(event)
    } else {
        store.updateScheduledEvent(event)
    }
    dismiss()
}
```

Because duplicate mode forces `isOpenedFromRepeatingOccurrence == false`, Save goes directly through this branch and never presents a recurrence-scope dialog.

- [ ] **Step 4: Build both platforms**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath /tmp/DayTimelineScheduledDuplicateMac CODE_SIGNING_ALLOWED=NO build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -quiet -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/DayTimelineScheduledDuplicateIOS CODE_SIGNING_ALLOWED=NO build
```

Expected: both commands exit with status 0.

---

### Task 2: Expose Duplicate from Scheduled Event details

**Files:**
- Modify: `Views/TimelineItemDetailView.swift:3-130`
- Modify: `Views/TimelineItemDetailView.swift:430-470`
- Modify: `Views/TimelineItemDetailView.swift:820-860`

**Interfaces:**
- Consumes: `EditScheduledEventView(... createsDuplicate: true)` from Task 1 and the selected `ScheduledOccurrenceContext` carried by `SelectedTimelineItem.scheduledEvent`.
- Produces: a Duplicate button for both Actual Sessions and Scheduled Events, plus a private `ScheduledEventDuplicateDraft` presentation model.

- [ ] **Step 1: Add occurrence-aware presentation state**

Add:

```swift
@State private var duplicateScheduledEventDraft: ScheduledEventDuplicateDraft?
```

Define near the other private detail models:

```swift
private struct ScheduledEventDuplicateDraft: Identifiable {
    let id = UUID()
    var event: ScheduledEvent
    var occurrenceContext: ScheduledOccurrenceContext?
}
```

- [ ] **Step 2: Generalize the detail Duplicate button**

Replace the Actual-only condition with:

```swift
if canDuplicateTimelineItem {
    Button("Duplicate") {
        presentDuplicateTimelineItem()
    }
    .buttonStyle(.bordered)
}
```

Implement the dispatcher:

```swift
private var canDuplicateTimelineItem: Bool {
    switch item {
    case let .actualSession(id):
        return store.actualSession(id: id) != nil
    case let .scheduledEvent(id, _):
        return store.scheduledEvent(id: id) != nil
    }
}

private func presentDuplicateTimelineItem() {
    switch item {
    case let .actualSession(id):
        duplicateActualSession = store.actualSession(id: id)
    case let .scheduledEvent(id, occurrenceContext):
        guard let event = store.scheduledEvent(id: id) else { return }
        duplicateScheduledEventDraft = ScheduledEventDuplicateDraft(
            event: event,
            occurrenceContext: occurrenceContext
        )
    }
}
```

Remove the now-redundant Actual-only `canDuplicateActualSession` and `presentDuplicateActualSession()` helpers.

- [ ] **Step 3: Present the prefilled new-event editor**

Add a sheet beside the Actual duplicate sheet:

```swift
.sheet(item: $duplicateScheduledEventDraft) { draft in
    NavigationStack {
        EditScheduledEventView(
            store: store,
            event: draft.event,
            occurrenceContext: draft.occurrenceContext,
            createsDuplicate: true
        )
        .navigationTitle("New Scheduled Event")
    }
}
```

- [ ] **Step 4: Build both platforms again**

Run the two Task 1 build commands again.

Expected: macOS and iOS Simulator builds both exit with status 0.

- [ ] **Step 5: Perform focused acceptance checks in Xcode**

1. Open a non-repeating Scheduled Event, tap Duplicate, and verify all fields are prefilled, Delete is absent, and Save creates a second event with a different ID.
2. Open one occurrence of a repeating event, tap Duplicate, and verify the concrete occurrence date/time is shown with `Repeat: None`.
3. Cancel both flows and verify no additional event appears.
4. Save the repeating occurrence duplicate and verify the original recurring series is unchanged.

