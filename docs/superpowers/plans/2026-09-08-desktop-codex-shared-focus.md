# Desktop Codex and Shared Focus Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build synchronized focus state, a Mac menu bar timer, a safe local command bridge, and a personal Codex plugin for DayTimeline.

**Architecture:** DayTimeline remains the only writer to its SwiftData stores. CloudKit synchronizes a compact shared focus record; a file-based request bridge wakes the Mac app through a URL scheme; a Python stdio MCP server exposes typed tools.

**Tech Stack:** SwiftUI, SwiftData, CloudKit, AppIntents/ServiceManagement, JSON, Python stdio MCP, Codex plugins.

**Spec:** `docs/superpowers/specs/2026-09-08-desktop-codex-shared-focus-design.md`

## Global Constraints

- macOS 14 and the existing iOS deployment target remain supported.
- Do not sync per-second timer ticks.
- Keep Live Activity and Family Controls state device-local.
- DayTimeline is the only process that writes SwiftData.
- Every deletion requires a fresh confirmation token.
- The directory is not a Git repository; do not initialize or commit Git.

---

### Task 1: Shared focus policy and persistence

**Files:** create `Shared/Models/SharedFocusSessionPolicy.swift`; modify `Shared/Persistence/PersistentModels.swift`, `DayTimelineApp.swift`; test `Tests/SharedFocusSessionPolicyTests.swift`.

**Interfaces:** Produce `SharedFocusSessionState`, `SharedFocusSessionSnapshot`, and `SharedFocusSessionPolicy.resolve(local:incoming:)` plus `PersistedSharedFocusSession` in the synchronized schema.

- [x] Write policy tests for local remaining-time calculation, revision precedence, finish terminality, and one-active-session selection.
- [x] Run the standalone Swift test and confirm it fails because the policy is missing.
- [x] Implement the pure policy and persisted model, then add the model to synchronized and migration schemas.
- [x] Run the policy test until it passes and build both platforms.

### Task 2: Reconcile shared and local timers

**Files:** create `Shared/Stores/SharedFocusCoordinator.swift`; modify timer start/pause/resume/finish entry points and `Shared/Stores/CalendarStore.swift`; test `Tests/SharedFocusCoordinatorPolicyTests.swift`.

**Interfaces:** Produce `SharedFocusCoordinator.start`, `applyRemoteState`, `pause`, `resume`, and `finish`; use a stable origin device ID and shared session ID.

- [x] Write failing tests for state transition commands and terminal-state idempotency.
- [x] Implement transition policy and coordinator calls at every existing timer mutation point.
- [x] Verify repeated finish transitions remain terminal and existing local timer behavior remains intact.

### Task 3: macOS menu bar and login item

**Files:** create `Views/SharedFocusMenuBarView.swift`, `Shared/Utils/MacLaunchAtLogin.swift`; modify `DayTimelineApp.swift`; test `Tests/SharedFocusMenuBarPolicyTests.swift`.

**Interfaces:** Produce a pure presentation snapshot and a conditional `MenuBarExtra`; expose Pause, Resume, Finish, and Open actions.

- [x] Implement the menu bar scene and one-second local display ticker.
- [x] Register launch at login on macOS.
- [x] Build macOS and verify running/paused/completed display behavior through the shared policy.

### Task 4: Typed desktop command bridge

**Files:** create `Shared/Automation/DayTimelineCommand.swift`, `Shared/Automation/DayTimelineCommandExecutor.swift`, `Shared/Automation/DayTimelineCommandInbox.swift`; modify `DayTimelineApp.swift`, `DayTimeline-Info.plist`; test `Tests/DayTimelineCommandTests.swift`.

**Interfaces:** Produce Codable request/response envelopes, a fixed command enum, ISO-8601 payload types, and prepare/confirm deletion tokens with five-minute expiry.

- [x] Write failing decoding, validation, and deletion-expiry tests.
- [x] Implement query/create/update operations for Plan, Actual, DDL, Personal Task, Tiny Task, and focus controls.
- [x] Add the `daytimeline` URL scheme and resilient background inbox processing.
- [x] Run bridge tests and a request/response smoke test against the Mac app.

### Task 5: Personal Codex plugin

**Files:** create personal plugin `daytimeline` with `.codex-plugin/plugin.json`, `.mcp.json`, `mcp/daytimeline_server.py`, and `skills/daytimeline/SKILL.md`; update the personal marketplace through the plugin-creator helper.

**Interfaces:** Expose `list_items`, `create_item`, `update_item`, `prepare_delete`, `confirm_delete`, `get_focus`, `start_focus`, `pause_focus`, `resume_focus`, and `finish_focus`.

- [x] Scaffold the personal marketplace-backed plugin with MCP and skill folders.
- [x] Implement JSON-RPC stdio handling and bridge request correlation without third-party packages.
- [x] Mark read-only and destructive tool metadata correctly and document natural-language examples.
- [x] Validate the plugin, run an MCP initialize/list-tools smoke test, then perform a read-only DayTimeline query.

### Task 6: End-to-end verification and roadmap reminder

**Files:** modify this plan checklist and `README.md` roadmap.

- [x] Run all new standalone tests.
- [x] Build macOS and iOS from task-specific derived-data directories.
- [x] Verify shared focus transition and terminal-state policies used by the phone and Mac menu bar.
- [x] Confirm the roadmap contains the three-second LAN trigger and sub-second server/APNs trigger.
