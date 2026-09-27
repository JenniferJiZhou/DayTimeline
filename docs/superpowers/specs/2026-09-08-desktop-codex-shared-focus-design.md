# Desktop Codex and Shared Focus Design

## 用户侧设计文案

在 iPhone 或 Mac 任一端开始专注后，两端看到的是同一个计时，而不是各自复制一份计时器。Mac 菜单栏收到共享状态后按本机时钟连续显示秒数，因此不需要每秒上传数据；暂停、继续和结束会作为状态变化同步回另一端。短暂离线时计时仍会继续，重新联网后以更新版本较新的状态为准，结束状态不会被旧消息重新打开。

Codex 插件可读取、新建和修改 Plan、Actual、DDL、Personal Task、Tiny Task，也可开始、查看、暂停、继续和结束专注。删除固定分两步：先展示准确对象并取得五分钟确认码，再执行删除，避免一句含糊的话直接删错数据。

当前版本使用已有的 iCloud / CloudKit 同步，不逐秒传输，所以不会因为菜单栏计时而持续制造网络和渲染压力。以后复查跨设备延迟时，如果同一局域网内经常超过 3 秒，就提醒评估局域网直连；如果需要异地、后台也能稳定做到亚秒级控制，再提醒升级到服务器加 APNs。普通版本先不为尚未发生的问题增加服务器成本和复杂度。

## Goal

DayTimeline exposes its calendar and task operations to a local Codex plugin on Mac. A focus timer started on iPhone appears in a Mac menu bar item and both devices show and control one shared session.

## User-visible behavior

- DayTimeline launches at Mac login without opening its main window.
- The menu bar item appears only while a shared focus session is running, paused, or awaiting completion handling.
- The item shows the title and a locally calculated elapsed or remaining time. It offers Pause, Resume, Finish, and Open DayTimeline.
- A timer started on either device creates one CloudKit-synchronized focus session. Devices synchronize state transitions, not per-second ticks.
- The originating device creates the final Actual Session exactly once. Other devices may control the timer but do not create a second Actual.
- The local Codex plugin can list, create, and update Plan, Actual, DDL, Personal Task, and Tiny Task records and can start, inspect, pause, resume, and finish focus sessions.
- Delete is a two-step operation: prepare returns the exact target and a short-lived confirmation token; confirm performs the deletion.

## Architecture

`PersistedSharedFocusSession` belongs to the synchronized SwiftData schema. It stores the session identifier, immutable start configuration, authoritative state, accumulated pause duration, originating device identifier, revision, and update time. Existing `PersistedActiveTimer` remains local because Live Activity identifiers, app shielding, and device lifecycle are device-specific.

`SharedFocusCoordinator` reconciles the shared record with the local active timer. It derives display time from timestamps, applies newer revisions, ignores repeated revisions, and lets the origin device create the Actual Session. The Actual uses the shared session identifier as its timer-origin identifier so completion is idempotent.

On macOS, `SharedFocusMenuBarView` observes the shared record. `SMAppService.mainApp` supplies launch-at-login behavior. The app stays available in the menu bar without presenting its main window during background launch.

The desktop command bridge uses a per-user request/response inbox under Application Support. The plugin writes one JSON request, opens the registered `daytimeline://command` URL to wake the app, and waits for the matching JSON response. DayTimeline validates and executes the command inside its own process, so it is the only writer to its live SwiftData store. Request and response files are atomically written and expire after five minutes.

The Codex plugin contributes an MCP server whose tools map to the command bridge. Tool results contain stable record identifiers and normalized ISO-8601 timestamps. Destructive tools require a confirmation token issued by `prepare_delete`.

## Synchronization rules

- One shared focus session may be active across all devices.
- Revisions increase for each state transition. A device applies only records newer than its last applied revision.
- Remaining time is calculated locally from `startedAt`, `countdownDuration`, `accumulatedPausedSeconds`, and `pausedAt`.
- CloudKit latency is visible as `Syncing…`; local ticking continues without network access.
- iOS keeps its existing notification, Live Activity, and app-blocking lifecycle. A remotely received transition is applied when iOS is allowed to run; background delivery may be delayed by the system.
- If two devices issue transitions against the same revision, the later `updatedAt` wins; `finished` cannot be reversed.

## Security and failures

- The command bridge accepts only a fixed command enum and typed JSON payloads.
- It rejects unknown fields, invalid time ranges, missing categories, stale confirmation tokens, and paths outside its own inbox.
- Commands return actionable errors without partially saving changes.
- The inbox contains no credentials and is restricted to the current macOS user.

## Verification

- Pure policy tests cover timer time calculation, revision ordering, terminal-state behavior, deletion confirmation expiry, and request validation.
- Store tests cover create/update/query operations and idempotent completion.
- macOS and iOS builds must pass.
- A native smoke test starts a session on one store, imports its synchronized snapshot into another, verifies menu-bar presentation state, and completes it once.
- Plugin validation and an MCP request/response smoke test must pass.

## Future upgrade checkpoint

Revisit transport after the CloudKit version is used in practice. Add local-network peer sync when the observed start/control latency is regularly above three seconds on the same network. Add a server/APNs transport when reliable sub-second remote control or immediate iPhone background enforcement is required. This checkpoint must remain in the project roadmap and be raised when cross-device latency is next reviewed.
