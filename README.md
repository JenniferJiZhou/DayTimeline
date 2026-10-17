# DayTimeline

A personal time-management app for iPhone, iPad, and Mac, built with SwiftUI
and SwiftData. It puts what you planned and what you actually did on the same
timeline, and syncs across devices through iCloud.

## Features

- **Calendar**: day, week, month, year, and custom views. The week view scrolls
  endlessly through a circular three-week carousel.
- **Plan vs. actual**: scheduled events with repeat rules, logged sessions,
  deadlines (DDL) with categories, memos, and a hierarchy of life categories.
- **Focus timer**: stopwatch and countdown modes, Live Activities and Dynamic
  Island, and one shared focus session across all devices via CloudKit.
- **Screen Time**: app blocking during focus and continuous-use reminders,
  through a DeviceActivity monitor extension and a report extension.
- **Time Matrix**: a two-axis planning grid under the Tasks tab (rows are life
  categories, columns are periods), with rollover, catch-up, and conflict repair.
- **Appearance**: multiple themes, custom colors, and handwriting fonts.
- **Automation (macOS)**: a Codex plugin with an MCP server that reads and
  writes plans, sessions, deadlines, memos, categories, and the focus timer
  through a file-based command bridge.

## Layout

| Path | Contents |
| --- | --- |
| `DayTimelineApp.swift` | App entry, SwiftData container setup, store split and recovery, DEBUG self-tests |
| `Views/` | All SwiftUI views |
| `Shared/Models/` | Value types and policies (pure Swift, no UI) |
| `Shared/Persistence/` | SwiftData `@Model` classes |
| `Shared/Stores/` | `CalendarStore`, `MatrixStore`, `SharedFocusCoordinator`, `AppCaptureReconciler` |
| `Shared/Utils/` | Layout math, Live Activity managers, notifications, Screen Time coordinators |
| `Shared/Automation/` | Command inbox and executor used by the Codex plugin |
| `ScreenTimeMonitorExtension/`, `ScreenTimeReportExtension/`, `TimerLiveActivityExtension/` | App extensions |
| `Tests/` | Standalone Swift and Python tests (see below) |
| `plugin-source/daytimeline/` | Codex plugin: `plugin.json`, MCP server, skill |
| `docs/superpowers/` | Design specs, plans, and notes |
| `Resources/Fonts/` | Bundled fonts (Open Font License; license files alongside) |

## Building

Open `DayTimeline.xcodeproj` in Xcode and run the `DayTimeline` scheme on a
Mac, or on an iPhone or iPad simulator. Deployment targets are macOS 14 and
iOS 17.

The project is signed with a personal team and uses these identifiers, which
belong to this account: bundle ID `com.JenniferJi.DayTimeline` (plus
`.ScreenTimeMonitor`, `.ScreenTimeReport`, `.TimerLiveActivity`), iCloud
container `iCloud.com.JenniferJi.DayTimeline.Sync`, and App Group
`group.com.JenniferJi.DayTimeline`.

Useful environment variables for a DEBUG build:

| Variable | Effect |
| --- | --- |
| `DAYTIMELINE_DISABLE_CLOUD_SYNC=1` | Open the stores without CloudKit |
| `DAYTIMELINE_RUN_STORE_SPLIT_SELF_TEST=1` | Run the persistence self-tests at launch and write a `SELF_TEST_PASSED` marker |
| `DAYTIMELINE_MATRIX_GRID_SMOKE=1` | Show a 20×20 Matrix grid with fake data on the Tasks tab |
| `DAYTIMELINE_TIMER_COMPLETION_STRESS=1` | Simulator only: add 10,000 synthetic sessions and 1,000 tasks once, then open a completed focus timer when there is no existing timer; forces CloudKit off |
| `CFFIXED_USER_HOME=/some/dir` | Redirect the home directory so tests never touch real data |

## Tests

Tests are standalone executables, not an Xcode test target. Run them all with:

```bash
Scripts/run-tests.sh
```

The script compiles each `Tests/*.swift` file with its dependencies, runs it,
and then runs the two Python plugin tests with `unittest`. A test passes when it
exits 0.

The shared-focus integration test links the built app module and uses isolated
Mac/phone test stores. Run it separately with
`bash scripts/run-shared-focus-tests.sh`. It covers stale registered objects,
phone completion stopping the Mac timer, duplicate delivery, and model-level
notification handling without a timer screen.

## Codex plugin

`plugin-source/daytimeline/` is a Codex plugin. Its MCP server
(`mcp/daytimeline_server.py`) writes JSON requests to
`~/Library/Application Support/DayTimelineCommandBridge/requests/` and reads
responses from `responses/`. The Mac app polls that folder and launches itself
if it is not running. Deletions require a two-step confirmation. See
`skills/daytimeline/SKILL.md` for the tool list and conventions.

## Roadmap notes

- Keep the CloudKit shared-focus transport while start and control latency stay
  acceptable.
- Revisit a local-network peer transport if same-network focus updates regularly
  take more than three seconds.
- Revisit a server plus APNs transport if reliable sub-second remote control or
  immediate iPhone background enforcement becomes necessary.
