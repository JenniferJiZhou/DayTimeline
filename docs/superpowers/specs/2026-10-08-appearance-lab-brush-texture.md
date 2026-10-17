# Appearance Lab brush material revision

User feedback: the procedural light spots were too fragmented and small, with unattractive edges. The provided example has broader connected pigment layers and visible warm variation in its light surfaces. Keep the existing background palette and production UI.

## Implementation

The built-in imagegen tool generated the neutral brush-density source `Resources/AppearanceLabBrushTexture.png`, using the attached screenshot only as a material reference. The Xcode resource membership now selects this source instead of the initial procedural map. The old map and generator remain as an unused earlier study.

`WatercolorField` decodes the source once and prepares two 1024-square alpha masks, centered on its mean tone. Their colors are mixed from the current base: gray-green pigment for dark surfaces and warm ochre pigment for light surfaces. The base stays opaque and unchanged; zero intensity and Reduce Transparency bypass the layers. Brush scale follows the existing size slider. Full-day masking and the Now boundary are unchanged.

macOS Debug build passed, and the native SwiftUI comparison was inspected at `/tmp/AppearanceLabTextureComparison.png`. First-render preparation occurs once; no physical-device frame-rate claim is made.

## Generation prompt (built-in tool, no CLI fallback)

Use case: stylized-concept. Asset type: seamless raster material texture for a SwiftUI calendar, NOT a mockup. Generate a square neutral grayscale pigment-density map covering the entire image, with medium gray average value. Study the attached reference ONLY for the quiet rustic painted-material feel visible in its large green and cream surfaces. Create broad connected overlapping wet watercolor-marker / thin matte gouache applications, with softly irregular brush-shaped contours, long interwoven semi-opaque strokes and gentle tonal transitions. About 6–10 major broad brush areas across the width, each merging into its neighbors; delicate paper tooth visible very faintly inside the paint. Tone range restrained midgrays roughly 40–60% brightness, no white spots, no isolated small blobs, no pepper grain, no camouflage, no fractal/cloud noise, no circular blooms, no cracks, no dried dark outlines, no borders or vignette. Fully painted from edge to edge. Flat lighting, no embossed shadows. Neutral gray only so the app can tint it with existing blue-green and warm cream colors. Seamless edges suitable for tiling. No objects, UI, typography, cards, lines or symbols. The screenshot is a STYLE REFERENCE, not an edit target; output only the material texture.
