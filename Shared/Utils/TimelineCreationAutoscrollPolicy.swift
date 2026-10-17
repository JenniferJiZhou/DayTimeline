import CoreGraphics
import Foundation

enum TimelineCreationAutoscrollPolicy {
    static func velocity(pointerY: CGFloat, viewport: CGRect) -> CGFloat {
        guard pointerY.isFinite, viewport.minY.isFinite, viewport.height.isFinite,
              viewport.height > 0 else { return 0 }
        let edge = min(44, viewport.height / 3)
        let top = min(max((viewport.minY + edge - pointerY) / edge, 0), 1)
        let bottom = min(max((pointerY - viewport.maxY + edge) / edge, 0), 1)
        return 480 * (bottom * bottom - top * top)
    }
    static func offset(from current: CGFloat, velocity: CGFloat, elapsed: TimeInterval,
                       minimum: CGFloat, maximum: CGFloat) -> CGFloat {
        guard current.isFinite, velocity.isFinite, elapsed.isFinite,
              minimum.isFinite, maximum.isFinite, maximum >= minimum else { return current }
        let step = velocity * CGFloat(min(max(elapsed, 0), 1.0 / 15))
        return min(max(current + step, minimum), maximum)
    }
}
