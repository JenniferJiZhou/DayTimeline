import CoreGraphics
import Foundation

@main
enum TimelineOverlayRevealPolicyTests {
    static func main() {
        // No panel on screen: the timeline keeps its current scroll range.
        assert(TimelineOverlayRevealPolicy.inset(overlayHeight: 0, edgeSpacing: 18) == 0)
        // The memo panel floats 18pt above the bottom edge, so the last slot
        // needs the panel's height plus that gap to scroll clear of it.
        assert(TimelineOverlayRevealPolicy.inset(overlayHeight: 120, edgeSpacing: 18) == 138)
        // A collapsed panel asks for less room.
        assert(TimelineOverlayRevealPolicy.inset(overlayHeight: 38, edgeSpacing: 18) == 56)
        // Fractional layout heights round up so the slot is never left under a sliver.
        assert(TimelineOverlayRevealPolicy.inset(overlayHeight: 44.2, edgeSpacing: 0) == 45)
        print("TimelineOverlayRevealPolicyTests passed")
    }
}
