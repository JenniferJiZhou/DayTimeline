# Custom Appearance Themes Design

## Goal

Add a Custom Appearance screen that lets the user switch the complete Category color theme and choose an opaque Calendar-only background. At the same time, make timeline sessions more solid and draw a thin Scheduled Session outline around the outer block perimeter while leaving its leading Category strip edge open.

## Settings Experience

Add **Custom Appearance** to Settings. The destination contains two independent sections:

1. **Category Theme** — one selected theme represented by named color swatches.
2. **Calendar Background** — one selected background represented by a larger color swatch.

Selections persist locally and apply immediately. The existing light/dark appearance setting remains independent.

## Category Themes

Every theme exposes ten display colors so the existing preset color roles can be mapped consistently.

### Default

Preserve the current ten preset options and their existing rendering:

- Light Pink
- Pink
- Orange
- Yellow
- Light Green
- Green
- Teal
- Blue
- Deep Blue
- Purple

### Modern Earth

- Cream `#F2E9D8`
- Slate Blue `#59718A`
- Teal `#2F6F6D`
- Terracotta `#E07A47`
- Mustard `#D4A72C`
- Sage Green `#8FA68F`
- Dusty Rose `#C47C8A`
- Deep Plum `#5B3462`
- Charcoal `#303238`
- Soft Lavender `#A58FA6`

### Aurora Ember

- Midnight Ink `#07161B`
- Deep Teal `#0D3336`
- Petrol `#17545A`
- Ocean Teal `#2B7378`
- Mist Cyan `#86BEC1`
- Warm Sand `#D2AF78`
- Apricot Glow `#F3A066`
- Ember Orange `#E9653F`
- Coral Flare `#F05F50`
- Electric Indigo `#4C46C8`

### Electric Bloom

- Tiger Flame `#FE6237`
- Sunflower Gold `#FFB62E`
- Maya Blue `#7CC3FF`
- Electric Sapphire `#4164FF`
- Hot Coral `#FF6B75`
- Orchid Violet `#8B5CF6`
- Aqua Mint `#38D4C5`
- Emerald Pulse `#35A76F`
- Midnight Blue `#18254A`
- Cloud Silver `#AAB8C8`

## Theme Mapping

Persist Category color roles as they are today. Do not rewrite SwiftData Category rows when the theme changes.

At display time:

1. Resolve the current Default color for a named preset such as `blue`, `pink`, or `teal`.
2. In the Default list order shown above, assign the ten Default roles to the ten selected-theme colors using deterministic nearest-color matching without reusing a theme color. Each role takes the closest still-unassigned color using squared sRGB distance, with palette order as the tie-breaker.
3. Render the Category and every linked Session using the color assigned to its stored role.

The mapping is one-to-one, deterministic, and reversible. Every theme color appears once in the Category color picker, and selecting a swatch stores its underlying Default role rather than rewriting the Category with a theme-specific HEX value. Switching back to Default restores the exact original rendering.

Color names using the `custom:#RRGGBB` format bypass theme mapping and render their stored HEX value unchanged. Automatically derived child colors currently stored in this same custom format also remain unchanged because the data model cannot reliably distinguish them from manually selected custom colors without a schema change.

## Calendar Background

Provide these choices:

- Follow System
- Maroon `#390007`
- Neon Navy `#131940`
- Bone White `#D6D1C0`
- Black Armor `#030303`
- Demitasse `#40342B`
- Dark Soul `#515159`

For a selected color, use its HEX value as a `100%` opaque Calendar canvas background. Apply it only to Day, Week, Month, Year, custom-date, and custom-week Calendar presentations. Timer, Tasks, Stats, Settings, Category managers, editors, and sheets keep their native system backgrounds. The Calendar Background selector itself also stays on the system Settings background and shows each choice only as a swatch preview.

Calendar root containers and empty grid/canvas regions remain transparent above the selected solid color. Grid lines, headers, month cards, Session blocks, controls, and toolbars keep their existing local treatments and render directly over that canvas.

For a fixed background color, compute standard sRGB relative luminance. Values at or above `0.45` use the Calendar's light color scheme so text and grid details are dark; lower values use the dark color scheme so text and grid details are light. This automatic contrast affects only the Calendar subtree and does not change the app's existing system/light/dark preference.

`Follow System` adds no custom canvas color or Calendar-only color-scheme override and reproduces the current background exactly.

## Timeline Session Treatment

- Actual Session background opacity changes from `0.28` to `0.56`.
- Scheduled Session background opacity changes from `0.22` to `0.35`, making it visibly lighter than Actual Sessions.
- Custom timeline presentations that currently use separate values adopt the same `0.56` Actual and `0.35` Scheduled values.
- Running timer blocks continue to use the Actual Session treatment unless an existing view explicitly identifies them separately.
- Draw a `1pt` dashed Scheduled Session outline on the outer block perimeter in day, week, and custom timeline blocks. The outline follows the top, rounded right side, and bottom edges, starts and ends immediately after the 7-point leading Category strip, and never draws the left vertical edge.
- The solid leading Category strip serves as the block's left boundary, with no differently colored dashed line beside it. Preserve any non-dashed selection or comparison outlines.

## Structure

- Define Category theme and app-background option models in a focused appearance model file.
- Keep selected values in local preferences using stable raw identifiers.
- Centralize HEX parsing, preset-to-theme matching, and timeline opacity constants so every timeline view uses the same behavior.
- Add one reusable Calendar canvas modifier that applies the opaque choice and automatic Calendar-only contrast at `TimelineRootView`.
- Add one reusable open-left Scheduled outline shape so day, week, and custom blocks share the same outer-perimeter geometry.
- Add the new Custom Appearance destination to the existing Settings navigation.

No SwiftData or CloudKit schema change is required.

## Error and Compatibility Behavior

- Unknown or removed theme identifiers fall back to Default.
- Unknown background identifiers fall back to Follow System.
- Invalid Category custom HEX values keep the current gray fallback behavior.
- Existing persisted Category names and colors remain untouched.
- Appearance selections are device-local and do not affect synchronized calendar data.

## Validation

- Add tests that every theme has ten colors and all HEX values parse.
- Add tests that Default reproduces the current named preset colors.
- Add tests for deterministic nearest-color mapping and custom HEX bypass.
- Update timeline presentation tests to expect `0.56` Actual and `0.35` Scheduled opacity.
- Verify the `1pt` Scheduled outline follows the outer top, right, and bottom edges in day, week, and custom timeline blocks, with no left vertical segment beside the Category strip.
- Verify each solid Calendar Background appears at its exact HEX color across Day, Week, Month, Year, custom-date, and custom-week canvases.
- Verify automatic Calendar-only contrast selects dark content for luminance `>= 0.45`, light content below `0.45`, and no override for Follow System.
- Build the complete macOS and iOS targets.
- Visually inspect all four Category themes and all seven Calendar Background choices in Day, Week, Month, Year, and both Custom modes. Confirm non-Calendar tabs, Settings, managers, and editors retain their system backgrounds.
