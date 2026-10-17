# Vintage Print in Appearance Lab

Approved scope: a separate Vintage Print tab alongside Wet Pigment. Keep the current imported backgrounds, category and subcategory palette, typography, layouts and read-only data boundary. Reference the supplied illustration only for ink coverage, grain and dry-brayer character; do not reproduce its birds, circle, buttons or color arrangement.

The new per-surface print studies use independent settings and leave watercolor studies intact. Version-1 drafts without the new printTextures field decode with empty print studies. Import Current Appearance refreshes only the palette and retains both sets of studies.

## Live backgrounds (2026-10-14)

Approved follow-up: both styles, Texture Studio and the palette sheet now follow the app's current solid background and past/future combination automatically. The view observes only `dayTimeline.appBackground` and `dayTimeline.temporalBackground` with read-only AppStorage usage, then overlays those two values onto a copy of the saved palette. Automatic following never assigns to the saved draft, never writes production preferences, and retains captured category theme, categories/subcategories, session style and capture date.

Per-background watercolor and print studies remain independent and saved. Changing from two background surfaces to one clamps the Studio's selected surface index. Import Current Appearance is still available for explicitly refreshing the saved theme/category snapshot; it is no longer needed for background changes.

macOS and iOS Debug builds passed for this follow-up. Model tests passed for the immutable background overlay, retained snapshot fields and untouched saved storage. Independently linked native tests passed for Sea Blue and Sea Blue → Beige routing and both material types' clean base colors. Source review found no actionable issue; live interaction with an already-open sheet was not exercised on a physical device.

Static grayscale density masks are tinted with nearby tones on backgrounds and behind card text. Ink and grain maps are prepared once per process, not on timer ticks. Reduce Transparency removes the texture. This is not a measured frame-rate guarantee.

## Seam correction (2026-10-14)

The generated scan's opposite edges are not exactly periodic. Ordinary tiling produced a repeat-boundary step: a native 900×1000 Sea Blue render measured an averaged red-channel jump of 3.047/255 at the 384 pt and 768 pt vertical joins. The material now draws cached masks in alternating reflected tiles, joining identical scan edges, while retaining the same saved scale, opacity and colors. Tile extents align to physical pixels to avoid fractional-edge antialiasing lines. No image asset was edited and no larger texture atlas is cached.

The new native continuity regression failed against the old renderer, then passed after the fix for default scale, 0.75 scale and 1.3 scale at 2× Retina resolution, across at least two joins in both axes and all RGB channels. A 0.125 pt fractional placement at Retina resolution also passed. The corrected material was visually inspected. macOS/iOS builds passed. The full standalone runner again reported 47 passed and the one pre-existing AppearanceLabRenderingTests module-linking failure; independently linked final native tests passed. Physical-device frame rate was not measured.

Corrected native preview: /Users/jenniferzhou/.codex/visualizations/2026/09/29/01a0eb31-331c-7283-ada0-9d1716037f84/vintage-print-seam-fixed.png.

## Original asset provenance

- Built-in imagegen tool, generation with the user's screenshot as a material-only reference.
- Project asset: Resources/AppearanceLabPrintTexture.png.
- Original output: /Users/jenniferzhou/.codex/generated_images/01a0eb31-331c-7283-ada0-9d1716037f84/exec-e7503baa-9b60-47a9-ab04-c630437b3219.png.

## Verification

- macOS and generic iOS Debug builds passed without installing or launching the production app.
- Draft tests passed: old JSON compatibility, print/watercolor separation, independent surface settings, unchanged production preference keys, and bounded opacity.
- Independently linked native rendering tests passed: bundled mask decoding, exact clean base colors, visible print variation on Navy Blue and Beige, and correct Lab temporal palette routing.
- Full standalone runner: 47 passed, one compile failure in AppearanceLabRenderingTests because the existing runner does not link the DayTimeline app module. The native test was run separately against the Debug module and passed; the runner integration problem predates this change.
- Material comparison rendered directly with SwiftUI: /Users/jenniferzhou/.codex/visualizations/2026/09/29/01a0eb31-331c-7283-ada0-9d1716037f84/vintage-print-comparison.png. This is a material preview with a sample card, not a screenshot of the user's live calendar.
- Independent scoped source/asset review found no actionable print-specific bug. Physical-device scrolling frame rate and actual accessibility-setting toggling were not measured.

## Final generation prompt

+ Use case: stylized-concept
 Asset type: seamless neutral grayscale ink-density texture for a native SwiftUI vintage-print material, not an illustration or UI mockup.
 Input images: Image 1 is a MATERIAL/BRUSHWORK reference only. Do not reproduce its shapes, composition, birds, circle, colored sections, corner radius or buttons.
 Primary request: generate a square, flat, edge-to-edge scanned vintage screenprint / risograph ink surface, with fine uncoated paper fibers, tiny ink-grain pinholes, matte mottled ink coverage, soft broad irregular uneven inking, and restrained mostly horizontal dry-brayer marks. A modest low-frequency spread of ink density with fine tactile print grain layered over it; NOT watercolor clouds.
 Color palette: neutral grayscale only, medium-gray overall with restrained lighter and darker ink variation. Preserve midtone detail, not black-white speckle.
 Composition: entire canvas is only a continuous printed material texture, uniform visual weight, no focal point, no edge vignette, seamless tileable edges, no perspective or photographed sheet edges.
 Constraints: no scene, no objects, no birds, no sun, no circles, no geometry, no text, no UI, no symbols, no colored pigments, no torn paper, no large scratches, no obvious bands, no white cloud patches, no watermark. This will be used as a density mask tinted by the app's existing palette.
