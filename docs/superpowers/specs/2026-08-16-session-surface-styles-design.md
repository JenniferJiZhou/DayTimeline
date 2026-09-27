# Session Surface Styles Design

## Goal

Increase the opacity of every Actual and Planned Session, adapt that opacity to the selected Calendar background, and add an optional `Ember` Session style inspired by the supplied references. Preserve the current clean treatment as the default and as an immediate fallback.

## Confirmed Visual Direction

The first, brighter reference defines Actual Sessions: saturated color, a brighter warm edge, stronger internal texture, and a more active glow. The second, darker reference defines Planned Sessions: a dimmer and hazier version of the same Category color, with restrained texture and glow.

Actual and Planned Sessions must remain recognizable as two states of the same Category color. They differ through opacity, luminance, saturation, texture strength, edge treatment, and the existing Planned outline rather than through unrelated colors.

## Settings Experience

Add a third section named **Session Style** to **Custom Appearance**, alongside Category Theme and Calendar Background.

Provide two persistent choices:

- **Clean** — the current flat, uncluttered Session surface with the new opacity rules.
- **Ember** — the layered glowing and textured Session surface described below.

`Clean` is the default for existing and new installations. Changing the option applies immediately without changing Category or Session data. Each setting row includes a small representative preview so the distinction is visible before selection.

The preference is device-local and uses a stable raw identifier. An unknown or removed value falls back to `Clean`.

## Background-Adaptive Opacity

Replace the current global `0.56` Actual and `0.35` Planned values with the following resolved values. These values apply to both `Clean` and the base layer of `Ember`.

| Calendar Background | Actual | Planned |
| --- | ---: | ---: |
| Follow System | `0.66` | `0.45` |
| Maroon | `0.74` | `0.53` |
| Neon Navy | `0.74` | `0.53` |
| Bone White | `0.63` | `0.42` |
| Black Armor | `0.74` | `0.53` |
| Demitasse | `0.70` | `0.49` |
| Dark Soul | `0.71` | `0.50` |

Maroon, Neon Navy, and Black Armor intentionally share identical values. Actual remains more opaque than Planned for every background. The lighter Bone White canvas uses the softest values while still increasing both states relative to the previous implementation.

The selected Calendar background is resolved once by a focused presentation policy and supplied to every Session surface. Views must not duplicate the table.

## Clean Style

`Clean` preserves the existing flat Category-color fill, solid leading Category strip, corner radii, content layout, and Planned outline. It changes only the background-resolved opacity and any contrast adjustment required to keep Session text readable.

Planned Sessions retain the existing `1pt` dashed outer outline. It follows the top, rounded right side, and bottom edges, starts and ends immediately after the 7-point leading Category strip, and never draws the left vertical edge.

## Ember Style

Render Ember at runtime from the resolved Category color. Do not require a separate raster asset for each color and do not use continuously animated fire.

The reusable surface consists of these clipped layers:

1. A Category-color base using the background-adaptive opacity table.
2. A soft directional gradient with a brighter upper/leading region and a deeper lower/trailing region.
3. Two broad, irregular radial highlights whose positions are deterministically derived from the Session identifier.
4. A subtle, deterministic fine-grain texture.
5. A thin inner edge highlight.

The generated positions remain stable across view refreshes, resizing, scrolling, and relaunches. They must not use a new random value during rendering.

### Actual Ember

- Uses the brighter, more saturated reference.
- Shows the stronger directional highlight, radial glow, texture, and edge light.
- Uses a continuous outer highlight.
- Maintains enough variation to feel organic without resembling an animated flame or obscuring text.

### Planned Ember

- Uses the darker, hazier reference.
- Uses approximately half the Actual texture and glow strength.
- Slightly reduces saturation and highlight luminance while preserving the underlying Category identity.
- Retains the `1pt` open-left dashed outline at reduced brightness so the outline remains legible without competing with the texture.

## Text Contrast

Resolve Session foreground content from the final rendered surface rather than only from the Calendar canvas color. Choose a light or dark primary foreground using calculated contrast, and derive secondary text from that primary foreground at a reduced emphasis.

This applies consistently to title, time, Category metadata, and location text. Linked-item badges may retain their semantic tint only when it continues to meet readable contrast; otherwise they use the resolved Session foreground.

## Scope and Size Adaptation

Use one reusable `SessionBlockSurface` in every view that renders the colored timed-session cards:

- Day timeline
- Week timeline
- Custom date timeline

Running timer blocks continue to use the Actual treatment. Existing selection and comparison outlines remain independent and must not be replaced by the surface.

Compact representations that are too small to show texture clearly use progressive simplification:

- Normal Session blocks use all applicable layers.
- Short blocks omit fine grain but retain the gradient and edge treatment.
- Minimal blocks use only the adaptive base fill and edge so the surface does not become muddy.

Custom Week comparison cells, Month cells, Year summaries, dots, badges, and list rows do not currently render full colored Session cards, so they keep their existing compact presentation. Their underlying Category colors continue to follow the selected Category theme.

## Accessibility and Performance

- Surfaces are static. No timeline, repeating animation, or continuously changing shader is introduced.
- Reuse the same surface implementation and deterministic parameters across macOS and iOS.
- Avoid offscreen raster assets per Session or Category.
- When Reduce Transparency is enabled, omit texture and broad glow layers while preserving adaptive opacity, contrast, state distinction, and the Planned dashed outline.
- Very small Session blocks automatically use the simplified surface independent of the accessibility setting.
- Session hit targets, clipping, selection behavior, and accessibility labels remain unchanged.

## Structure

- Add a `SessionSurfaceStyle` preference model with `clean` and `ember` cases.
- Extend the appearance preferences with a stable Session-style key and a `Clean` fallback.
- Extend the centralized timeline presentation policy to resolve Actual and Planned opacity from `AppBackgroundChoice`.
- Add one reusable surface view that accepts Category color, Session state, selected style, selected background, stable identifier, size class, and accessibility state.
- Keep the open-left Planned outline as a reusable shape outside the fill renderer.
- Update Day, Week, and Custom Date full-block call sites to use the shared surface.

No SwiftData or CloudKit schema change is required.

## Error and Compatibility Behavior

- Unknown Session-style identifiers resolve to `Clean`.
- Unknown Calendar-background identifiers continue to resolve to Follow System.
- Invalid custom Category colors retain the existing gray fallback.
- Existing Category, Scheduled Event, Actual Session, and timer records remain untouched.
- Switching from Ember back to Clean restores a flat surface immediately without data migration.

## Validation

- Test the `SessionSurfaceStyle` cases, stable raw identifiers, and Clean fallback.
- Test every background-to-opacity mapping exactly.
- Test that Actual opacity is greater than Planned opacity for every background.
- Test that Maroon, Neon Navy, and Black Armor return identical values.
- Test deterministic texture parameters for the same Session identifier and distinct stable parameters for representative different identifiers.
- Test size-based and Reduce Transparency simplification decisions.
- Preserve tests for the `1pt` open-left Planned outline in Day, Week, and Custom timeline layouts.
- Verify Clean and Ember in Day, Week, and Custom Date full blocks on Follow System, Bone White, Maroon, Neon Navy, and Black Armor backgrounds.
- Verify readable foreground contrast on light and dark Category colors.
- Verify dense Week views scroll and resize without texture movement or continuous rendering work.
- Build the complete macOS and iOS targets.
