# Timeline Appearance and Drag Design

## Scope

This change covers four focused UI behaviors on macOS and iOS:

1. Increase the parent-category color rail in Day and Week timeline blocks from 5 pt to 7 pt.
2. Add a persistent Appearance setting with System, Light, and Dark choices.
3. Correct the Day timeline drag-to-create coordinate offset while retaining the shared 15-minute snapping behavior used by Week.
4. Make Week view always display Monday through Sunday.

## Design

### Timeline blocks

Both reusable Day blocks and Week column blocks use a 7 pt parent-category rail. Scheduled-event dashed borders and existing block content rules remain unchanged.

### Appearance

Define a small appearance preference type with System, Light, and Dark values. Persist the selection locally with `AppStorage`. Settings presents the three choices in a compact picker. The app root maps System to no preferred color scheme, Light to light, and Dark to dark so the choice applies consistently to the main window and presented sheets.

### Day drag accuracy

Day currently places its timeline content below a 16 pt visual inset, but the gesture coordinate reaches the shared selection logic with that inset still included. At 72 pt per hour, this becomes roughly 13 minutes and then snaps to a visible 15-minute error. Normalize the Day gesture coordinate by the timeline top inset before creating `TimelineDragSelection`. Week continues to pass zero inset. Keep one shared snapping and selection implementation.

### Monday-first Week view

Compute the displayed Week interval with a Monday-first calendar local to Week view. Use that same calendar consistently for the week start, seven displayed dates, previous/next navigation, and range title. Do not alter the app-wide calendar, stored dates, recurrence rules, Day view, or Month view.

## Verification

- Unit-test timeline coordinate normalization, including Day's 16 pt inset and Week's zero inset.
- Unit-test Monday-first week start for dates throughout a week, including Sunday.
- Verify the appearance preference mapping for all three choices.
- Build the macOS app and the generic iOS Simulator app.
- Installation and device verification remain with the user in Xcode.
