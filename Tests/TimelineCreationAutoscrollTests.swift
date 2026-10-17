import CoreGraphics
import Foundation

@main enum TimelineCreationAutoscrollTests {
    static func main() {
        let viewport = CGRect(x: 0, y: 100, width: 300, height: 400)
        precondition(TimelineCreationAutoscrollPolicy.velocity(pointerY: 300, viewport: viewport) == 0)
        precondition(TimelineCreationAutoscrollPolicy.velocity(pointerY: 100, viewport: viewport) == -480)
        precondition(TimelineCreationAutoscrollPolicy.velocity(pointerY: 500, viewport: viewport) == 480)
        precondition(TimelineCreationAutoscrollPolicy.velocity(pointerY: 122, viewport: viewport) == -120)
        precondition(TimelineCreationAutoscrollPolicy.velocity(pointerY: 478, viewport: viewport) == 120)
        precondition(TimelineCreationAutoscrollPolicy.velocity(pointerY: -500, viewport: viewport) == -480)
        precondition(TimelineCreationAutoscrollPolicy.velocity(pointerY: 1500, viewport: viewport) == 480)
        precondition(TimelineCreationAutoscrollPolicy.velocity(pointerY: .nan, viewport: viewport) == 0)
        precondition(TimelineCreationAutoscrollPolicy.velocity(pointerY: 10, viewport: .zero) == 0)

        precondition(TimelineCreationAutoscrollPolicy.offset(from: 200, velocity: 480,
            elapsed: 1.0 / 60, minimum: -92, maximum: 1400) == 208)
        precondition(TimelineCreationAutoscrollPolicy.offset(from: -90, velocity: -480,
            elapsed: 1.0 / 60, minimum: -92, maximum: 1400) == -92)
        precondition(TimelineCreationAutoscrollPolicy.offset(from: 1395, velocity: 480,
            elapsed: 1.0 / 60, minimum: -92, maximum: 1400) == 1400)
        precondition(TimelineCreationAutoscrollPolicy.offset(from: 200, velocity: 480,
            elapsed: 2, minimum: -92, maximum: 1400) == 232,
            "A delayed frame must not jump the selection by several hours")
        precondition(TimelineCreationAutoscrollPolicy.offset(from: 200, velocity: 480,
            elapsed: 0, minimum: -92, maximum: 1400) == 200)
        print("PASS: creation edge speed, both directions, bounds, and delayed-frame limit")
    }
}
