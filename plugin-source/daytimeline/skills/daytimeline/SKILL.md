---
name: daytimeline
description: Query and change the user's DayTimeline Plan, Actual, DDL, personal tasks, Memos, and shared focus timer through the local Mac app.
---

# DayTimeline

Use the DayTimeline MCP tools when the user asks to inspect or change their DayTimeline data.

- Preserve the user's local timezone when converting natural-language dates to ISO-8601.
- List records first when an update target is ambiguous.
- Supply both `start` and `end` for Plan and Actual creation.
- Set `isAllDay: true` for an all-day Plan. Supply ISO-8601 `start` and exclusive `end`; the app normalizes them to local day boundaries.
- Use public kind `memo` for Memo items. `tinyTask` is an internal legacy storage name and must not be sent.
- A Memo can include `targetDate`, `targetTime`, `rangeStartDate`, `rangeStartTime`, `remindAt`, `isHighImportance`, and `isCompleted`.
- Memo dates and reminders use ISO-8601. Completing or deleting a Memo cancels its pending reminder; reopening it schedules a future reminder again.
- Use the category name the user gives. If omitted, the app chooses its first available leaf category.
- Use `list_categories` to inspect every active Life/Study and legacy DDL category. Category records include stable IDs, full display paths, parent IDs, colors, symbols, ordering, and task-category flags.
- DDL accepts active Life categories marked for tasks as well as legacy DDL categories. Prefer a full path such as `Study / ST3131`; a unique leaf name such as `ST3131` is also accepted. Never guess when duplicate leaf names exist.
- Use the category tools to create or update categories. Category deletion is a safe archive: call `prepare_delete_category`, show the exact category, and call `confirm_delete_category` only after the user confirms. A category with active children must not be archived until its children are handled.
- Use `list_plan_occurrences` with a bounded ISO-8601 range to inspect generated instances of repeating Plans. To remove one instance, call `prepare_delete_plan_occurrence`, show the exact occurrence, and call `confirm_delete_plan_occurrence` only after confirmation. This excludes only that occurrence and preserves the repeating series.
- Use `end_plan_series_from` with a stable `seriesID` and ISO-8601 `cutoffDate` when the user wants a repeating Plan to stop from a date onward. Occurrences before the cutoff remain, while occurrences starting at or after it are no longer generated. The cutoff only shortens an existing series; it never extends a series that already ends earlier.
- For deletion, call `prepare_delete`, show the returned exact record to the user, and call `confirm_delete` only after the user confirms.
- A shared focus timer is one session across devices. Do not start a second timer without telling the user the existing one will finish.
