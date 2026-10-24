import CoreGraphics
import Foundation

@main
enum TimelineOverlayRevealPolicyTests {
    static func main() {
        // No panel on screen: the timeline keeps its current scroll range.
        assert(TimelineOverlayRevealPolicy.inset(overlayExtent: 0, contentPadding: 16, gap: 8) == 0)
        // A 120pt memo panel 10pt above the edge reaches 130pt in. The timeline
        // already ends with 16pt of padding, so 122pt more leaves an 8pt gap.
        assert(TimelineOverlayRevealPolicy.inset(overlayExtent: 130, contentPadding: 16, gap: 8) == 122)
        // A collapsed panel asks for less room.
        assert(TimelineOverlayRevealPolicy.inset(overlayExtent: 48, contentPadding: 16, gap: 8) == 40)
        // Top cards 60pt tall: the 16pt top padding counts toward clearing them.
        assert(TimelineOverlayRevealPolicy.inset(overlayExtent: 60, contentPadding: 16, gap: 2) == 46)
        // An overlay shorter than the padding needs no extra room.
        assert(TimelineOverlayRevealPolicy.inset(overlayExtent: 10, contentPadding: 16, gap: 2) == 0)
        // Fractional layout heights round up so the slot is never left under a sliver.
        assert(TimelineOverlayRevealPolicy.inset(overlayExtent: 44.2, contentPadding: 16, gap: 2) == 31)
        print("TimelineOverlayRevealPolicyTests passed")
    }
}
