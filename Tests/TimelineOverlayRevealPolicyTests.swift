import CoreGraphics
import Foundation

@main
enum TimelineOverlayRevealPolicyTests {
    static func main() {
        // No panel on screen: the timeline keeps its current scroll range.
        assert(TimelineOverlayRevealPolicy.inset(overlayHeight: 0, edgeSpacing: 18) == 0)
        // The last slot needs just the memo panel's height plus a 2pt gap, not
        // the panel's distance from the screen edge as well.
        assert(TimelineOverlayRevealPolicy.inset(overlayHeight: 120, edgeSpacing: 2) == 122)
        // A collapsed panel asks for less room.
        assert(TimelineOverlayRevealPolicy.inset(overlayHeight: 38, edgeSpacing: 2) == 40)
        // Fractional layout heights round up so the slot is never left under a sliver.
        assert(TimelineOverlayRevealPolicy.inset(overlayHeight: 44.2, edgeSpacing: 0) == 45)
        print("TimelineOverlayRevealPolicyTests passed")
    }
}
