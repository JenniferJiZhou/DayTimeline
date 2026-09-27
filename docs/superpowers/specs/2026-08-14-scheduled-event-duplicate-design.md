# Scheduled Event Duplicate Design

## Goal

Add a Duplicate action for Scheduled Events that matches the existing Actual Session interaction and never creates data before the user saves.

## User Experience

- Show **Duplicate** in the Scheduled Event detail footer beside **Edit**.
- Tapping Duplicate presents a **New Scheduled Event** sheet using the existing Scheduled Event editor UI.
- Prefill the title, category, start and end, all-day state, location, note, and linked task or project.
- Hide Delete while creating the duplicate.
- Cancel dismisses the sheet without writing data.
- Save creates one new Scheduled Event with a new UUID.

## Recurrence Behavior

- A non-repeating event duplicates as another non-repeating event with the same values.
- When the selected item is an occurrence of a repeating event, duplicate only that occurrence.
- Use the selected occurrence's concrete start and end dates.
- Set the duplicate's repeat rule to `none` and clear recurrence end dates, exclusions, and custom recurrence values.
- Never ask for an edit scope while creating a duplicate.

## Implementation Shape

- Extend `EditScheduledEventView` with a `createsDuplicate` mode, following the existing `EditActualSessionView` pattern.
- In duplicate mode, assign a new event UUID and save with `CalendarStore.addScheduledEvent` instead of updating the source event.
- Add Scheduled Event duplicate state and presentation to `TimelineItemDetailView`.
- Keep the existing edit, delete, and recurring-occurrence behavior unchanged outside duplicate mode.

## Validation

- Build the macOS and iOS Simulator targets.
- Verify a normal event opens a prefilled duplicate and saves a separate event.
- Verify a repeating occurrence opens with its occurrence dates and `Repeat: None`.
- Verify Cancel creates nothing and duplicate mode exposes no Delete or recurrence-scope dialogs.
