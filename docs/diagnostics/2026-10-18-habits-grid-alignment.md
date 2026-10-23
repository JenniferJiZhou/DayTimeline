# Habits row alignment — 2026-10-18

## Correction

The pinned dates used exact 44-point rows, while a 52-point header spacer was a child of the same `LazyVStack` as the data rows. After the automatic jump to Today, lazy height estimation moved the data rows away from those fixed date positions. The header spacer is now outside the lazy stack; data rows remain lazy, with unchanged IDs and heights.

Native scroll bounds notifications can also arrive during SwiftUI layout. Publishing the pinned-header offset synchronously lost the initial refresh in a real mounted-view test. The macOS bridge now defers that binding update until after layout and skips unchanged values. No fixed corrective offset was added.

No production records, check-in rules, date policy, sync behavior or fonts changed. The running production app was not restarted.

## Regression evidence

`Tests/Native/HabitGridAlignmentTests.swift` mounts the actual `HabitGridView` in a private window outside the screen, using only an in-memory store. It runs the normal AppKit event loop, captures pixels and compares the date/body Today bands and check-in dot centers. It also checks that prepending days preserves the row's screen position and its check-in.

- RED against the original implementation, with a freshly compiled test: initial date center166.5, body center204.5 — 38-point mismatch.
- GREEN against the final implementation, with a freshly compiled test: initial203.5/203.5; vertical scroll, horizontal scroll, resize and prepend159.5/159.5.
- Three further complete native runs passed, including the prepend screen-position assertion.
- Visually inspected initial, horizontal and prepend captures; dates, dots and Today highlight share the same rows.
- macOS Debug and iOS Simulator builds succeeded. No live iPhone layout or gesture frame timing was measured.
- Full standalone suite: **68 passed, 0 failed**. An initial sandboxed attempt had60 passes and8 SwiftData macro-plugin compile failures; rerunning with the compiler's required permissions resolved those failures. Native rendering tests are separate from that suite.
- Independent scoped review found no blocking issue. Its suggested pre/post-prepend position assertion and test-window comment correction were incorporated.
- Whitespace validation passed.

Logs and captures: `/tmp/daytimeline-habit-alignment-OM4CBt/` (`final-red.log`, `final-green.log`, `final-mac-build.log`, `final-ios-build.log`).

## Native test invocation

Build the macOS Debug app with full Xcode, then compile the native test against that build's `DayTimeline.swiftmodule` and `DayTimeline.debug.dylib`. Recompile the test after each app rebuild: SwiftUI opaque return-type metadata must come from the matching module, not an earlier RED build.

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc \
  -parse-as-library -target arm64-apple-macosx14.0 \
  -I /path/to/Build/Products/Debug \
  Tests/Native/HabitGridAlignmentTests.swift \
  /path/to/Build/Products/Debug/DayTimeline.app/Contents/MacOS/DayTimeline.debug.dylib \
  -Xlinker -rpath -Xlinker /path/to/Build/Products/Debug/DayTimeline.app/Contents/MacOS \
  -o /tmp/habit-grid-alignment-tests
/tmp/habit-grid-alignment-tests
```

Optionally set `HABIT_ALIGNMENT_ARTIFACTS` to an existing writable directory to save each stage's PNG. The test does not read or modify the production database.
