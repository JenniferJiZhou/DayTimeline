# Appearance Lab — calendar foundation

The user approved an isolated experimental UI inside Appearance, beginning with Calendar Timeline. Preserve the production UI and its preferences. Start from the user's current category theme, actual subcategory assignments, background combination, and session style; do not substitute the reference image's green.

## Boundaries

- Settings → Appearance → Appearance Lab opens a full calendar workspace, with day/week navigation, real read-only event data, palette inspection, and independent texture controls.
- Capture the current palette into value types on first entry. Persist that snapshot and experiments under one versioned Lab-only preferences key. Reopening keeps the experiment; an explicit import action refreshes the palette.
- Production persistence models, category assignments, appearance settings, and calendar views are not edited by the Lab. Only Settings gets an entry point.
- Reuse read-only queries, overlap geometry, typography and session surface rendering. Experimental composition lives in separate files. No editing/deleting real events from this phase.
- Calendar backgrounds use opaque current base colors with six deterministic, low-contrast organic blooms and a cached seamless pigment-density map. A full-day texture is clipped at the same coordinate as the Now indicator so the texture does not stretch as time moves.
- Per-background texture settings support future distinct themes. Intensity zero gives the exact base color. Respect Reduce Transparency. Lab controls do not apply to the production app.
- Display day/week, previous/next/today, baseline/experiment comparison, real-data empty states, a palette sheet, and texture tuning. Retain category/subcategory color IDs and relationships. No invented events mixed into real data.

## Delivery and validation

Implement in the existing working checkout without disturbing pre-existing user changes. No deployment, production preference changes or data migration. Verify independent persistence, round-trip palette values, corrupt-storage handling, build for macOS and iOS Simulator, and inspect rendered UI using an isolated preview harness. This is the first working calendar design area, not completion of the app-wide redesign.

## Reference-directed texture revision

The user supplied `https://chatgpt.com/s/m_6ac726b68c78819189c6db9e96b84e3c` and a screenshot showing the initial Lab's oversized blurred highlights. The reference was viewed in the browser. The revised effect adds restrained multi-scale pigment density and reduces the broad bloom opacity to 28% of its previous value, retaining the user's base colors. A seamless 768 × 768 transparent monochrome map is generated offline by `Tools/GenerateAppearanceLabPigment.swift` and bundled as `Resources/AppearanceLabPigment.png` (about 576 KB). At runtime it is decoded once and tiled at a fixed point scale, with no per-frame noise generation. Reduce Transparency and zero-intensity bypass the texture. macOS and iOS Simulator builds passed with the resource bundled; the native SwiftUI comparison was rendered to `/tmp/AppearanceLabTextureComparison.png`. Physical-device frame rates are not measured.
