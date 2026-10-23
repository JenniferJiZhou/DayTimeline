# Tracker explicit incomplete records — 2026-10-20

Approved interaction:

- Blank means unrecorded; colorful effort-sized dots mean completed; two
  concentric hollow dark-gray circles mean explicitly not completed.
- Keep single-click behavior: an empty eligible cell checks in, either
  recorded mark opens the editor. No double-click gesture.
- Right-click on Mac or the standard iOS context-menu long press offers
  Mark Completed / Mark Incomplete. Existing records also offer Edit.
- The editor has a Completed / Not completed selector. Status and note are
  drafts until Save. Cancel discards both. Incomplete records keep the note
  and previous effort size, so switching back to completed loses neither.
- Removing a record restores blank, retaining the synchronization tombstone.

Storage:

`PersistedHabitEntry.isIncomplete` is a new default-false additive field.
Existing `isCompleted == false` records mean removal, so they cannot be
reused to mean explicit incomplete without a separate flag. `recordedEntry`
includes completed or explicitly incomplete records and hides tombstones;
`completedEntry` retains its old completed-only contract. All copies of a
cell receive both flags and a timestamp newer than every known copy.

The repository currently uses stage-free V1 with inferred lightweight
migration (see `Shared/Persistence/DayTimelineSchema.swift` and the
2026-10-17 migration rehearsal). No stored property was renamed/retyped and
no migration stage was introduced.

Verification:

- RED: the existing native editor test was extended to choose incomplete
  before Save. Against the previous app module it failed at the missing
  completion selector, after passing its existing empty-caret check.
- GREEN: the real editor popover passes empty-note click/caret with Neucha,
  Chinese/English multiline input, incomplete Save/reopen, and Cancel
  preserving the original status and note. Accessibility distinguishes
  incomplete-with-note from unrecorded.
- Store tests cover a new incomplete day, disk reopen, notes/size retained
  when changing to completed, failed-save rollback, duplicate remote copies
  and clock skew, clearing back to blank, and rejection of future records.
- A disposable on-disk old habit schema (two models, stage-free V1) was
  created without the new field. The new model opens it, preserving a
  completed note and leaving the old removal blank. An incomplete write
  survives another process reopening the migrated database.
- In an isolated in-memory preview using the actual grid and editor, CUA
  right-clicked today's cell, selected Mark Incomplete, observed two gray
  rings and read back Not completed. Single-click opened that record's
  editor; selecting Completed and Save changed the grid back to its dot.
  The preview was closed. Production records and the running app were not
  changed by these checks.
- macOS Debug and generic iOS Simulator Debug builds succeeded.
- Full standalone suite: **68 passed, 0 failed** (`suite.log`).
- The existing native alignment test passes positioning, vertical/horizontal
  scrolling, resizing and prepending days. AppKit still logs Neucha weight
  descriptor warnings; no alignment assertion fails.
- A read-only scoped review reported no material issue.

Artifacts: `/tmp/daytimeline-incomplete-20261020/`, including
`editor-red.log`, `editor-green.log`, `migration.log`, `mac-build.log`,
`ios-build.log`, and temporary migration/preview fixture sources.

The schema rehearsal disables CloudKit and covers the habit models rather
than the app's complete split container. Real-device iPhone long press and
cross-device synchronization have not been exercised.
