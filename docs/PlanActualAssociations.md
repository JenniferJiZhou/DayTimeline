# Existing Plan / Actual associations

## Interaction

- Open a timed Plan, choose **Log Actual → Choose Existing Actual**, and select Actuals in the Day or Week calendar. Selection persists while changing dates. The floating bar shows the selected count and summed duration; **Link** saves the batch and returns to the Plan detail.
- Drag a session onto blank time or another session of the same type to move it. Its exact duration is preserved; the new start snaps to five minutes. Overlapping sessions use the existing side-by-side layout.
- Drop a Plan onto an Actual, or an Actual onto a Plan, to associate the existing records. Both time ranges and the Actual's title, category, note, and location remain unchanged.
- A Plan occurrence can have multiple Actuals. An Actual has one Plan link. Replacing another Plan link requires confirmation.
- Actual details offer **Remove Plan Link**. Linking, unlinking, and moving offer ten seconds of **Undo**.

## Data guarantees

Association writes reuse the existing Actual rows and snapshot fields; no database schema change or migration is required. A batch is fully validated before mutation and saved once. Recurring Plan movement detaches only the selected occurrence and transfers its existing links; other occurrences remain unchanged. A drop at the original time is a no-op.

Undo checks the affected time ranges and links before changing anything. If a record or its associations changed afterward, the old Undo is rejected rather than overwriting the later work. Compare shows one planned occurrence for multiple Actuals while retaining every Actual record.

Native source end/cancel callbacks clear drag state even when the gesture never reaches a valid target. Drag updates only affect the preview; data is saved on drop, not on every movement.

## Verification scope

`Tests/PlanActualAssociationTests.swift` exercises in-memory SwiftData persistence, batch atomicity, reassignment, deselection, unlink/Undo, stale Undo, exact-duration movement, one-occurrence detachment, no-op drops, Compare deduplication, and five-minute snapping. Existing archive tests are also run.

Mac picker selection/save/return and unlink/Undo are checked in an isolated in-memory calendar. Native drag end-to-end and device gesture feel require manual testing if the computer-use tool cannot deliver a native drop; a minimal system drag baseline is used to distinguish tool failures from app failures. Compilation is checked separately for macOS and iOS Simulator; neither compilation nor these tests guarantees device-level scrolling performance.
