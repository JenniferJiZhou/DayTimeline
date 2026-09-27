# Task 8 Review — Matrix Item Interactions and Needs Placement

## Spec Compliance

Approved against the Task 8 brief and the binding Time Matrix foundation design, based on read-only source inspection. The implementation keeps exactly one combined two-axis scroll owner (`Views/MatrixGridView.swift:276-361`), while the fixed headers are overlays synchronized from that scroll offset (`Views/MatrixGridView.swift:363-414`).

Matrix Item creation and editing use one detail view. It provides title and optional note fields plus read-only Row, Category, and Period, and disables Save after trimming whitespace/newlines (`Views/MatrixItemDetailView.swift:48-98`). Creation and update call only the corresponding MatrixStore APIs (`Views/MatrixItemDetailView.swift:100-121`); grid add inherits the selected row/Period (`Views/MatrixView.swift:172-197`), and a card click opens the same view in edit mode (`Views/MatrixGridView.swift:747-752`, `Views/MatrixView.swift:252-268`).

The Matrix Item-only context menu is correctly gated to non-pending Matrix Items. It exposes only later sorted Periods for both next/choose migration, hides migration/skip/delete from Hard Deadlines, and uses a destructive delete entry (`Views/MatrixGridView.swift:663-677`, `Views/MatrixGridView.swift:723-745`). The confirmation text and call path make the item-only deletion scope explicit (`Views/MatrixView.swift:113-125`, `Views/MatrixView.swift:292-301`).

Completion captures the original descriptor/index before persisting, persists immediately, then schedules using the exact ten-second policy (`Views/MatrixView.swift:311-332`; `Shared/Utils/MatrixPresentationPolicy.swift:21-25`). Per-card IDs own independent pending descriptors, tasks, and UUID tokens (`Views/MatrixView.swift:18-19`, `Views/MatrixView.swift:350-372`). The pending descriptor is restored in its original cell/index before rendering (`Views/MatrixGridView.swift:424-438`), and pending cards render gray with a strikethrough (`Views/MatrixGridView.swift:692-720`). The second checkbox write occurs before only that card's token/task is cancelled (`Views/MatrixView.swift:335-347`, `Views/MatrixView.swift:369-372`). View disappearance clears only transient state, so persisted completed items are not reconstructed after relaunch (`Views/MatrixView.swift:374-380`).

DDL completion passes the displayed occurrence in both directions (`Views/MatrixView.swift:321-325`, `Views/MatrixView.swift:337-342`). That occurrence assigns its displayed due date before CalendarStore uses it as the repeating-completion key (`Shared/Utils/DeadlineOccurrence.swift:14-18`, `Shared/Stores/CalendarStore.swift:756-765`).

The Needs Placement badge uses the combined Matrix Item plus unresolved-DLL count (`Views/MatrixView.swift:232-250`). Item repair restricts row choices to the retained life-category ID and sends placement through `MatrixStore.placeItem` (`Views/MatrixNeedsPlacementView.swift:98-129`, `Views/MatrixNeedsPlacementView.swift:150-188`), whose store-level guard independently rejects category mismatches and persists a `.manuallyPlaced` transition (`Shared/Stores/MatrixStore.swift:487-535`). The DDL view only explains missing row versus Period and opens Matrix Edit; it has no DDL placement action (`Views/MatrixNeedsPlacementView.swift:37-70`). The edit-sheet handoff dismisses Needs Placement before presenting Matrix Edit, avoiding the two-sheet collision (`Views/MatrixView.swift:382-388`).

Both new views are registered as file references, group children, and Sources entries once each (`DayTimeline.xcodeproj/project.pbxproj:55-56`, `DayTimeline.xcodeproj/project.pbxproj:255-256`, `DayTimeline.xcodeproj/project.pbxproj:523-524`, `DayTimeline.xcodeproj/project.pbxproj:825-826`).

## Strengths

- The pending-completion token check (`Views/MatrixView.swift:357-366`) prevents a late timer from hiding a card after its same-card reversal; cancellation also removes the task before it removes the pending descriptor (`Views/MatrixView.swift:369-372`).
- Capturing the actual `MatrixCellDescriptor` preserves the pre-completion title, source, cell, kind, and ordering keys during the ten-second state rather than reconstructing a stale or relocated card (`Views/MatrixGridView.swift:424-438`).
- Checkbox and detail actions are separate buttons (`Views/MatrixGridView.swift:692-715`), so a card click does not implicitly toggle completion. Matrix Item terminal/migration menu actions are also withheld while that card is pending (`Views/MatrixGridView.swift:723-745`).
- The focused source test verifies the key structural contracts, including one scroll owner, token handling, no Undo banner, occurrence-aware DDL toggle, and project registration (`Tests/MatrixInteractionSourceTests.swift:20-131`).

## Issues

### Critical

None.

### Important

None.

### Minor

1. The reported verification does not include wall-clock SwiftUI UI automation at the 9.9/10-second boundary. The source's main-actor token/cancellation ordering supports the intended race behavior (`Views/MatrixView.swift:335-372`), so this is a verification limitation rather than a concrete implementation defect.

## Assessment

Approved. No Critical or Important Task 8 defect was found in the specified files. The source implements the required interaction semantics, preserves the single scroll topology, contains the expected sheet-state handoff, and scopes DDL and Matrix Item actions correctly. No suites were rerun for this review.
