import CoreGraphics
import QuartzCore

// The release glide starts at the finger's speed, never passes or backs away
// from its target, settles in under a second, and a quick second flick goes
// one week further than the snap it interrupted.

@main
enum CircularWeekGlideTests {
    static func main() {
        let width: CGFloat = 1000

        // A flick released at 0.4 toward week 1.
        let flick = CircularWeekGlide(from: 0.4, to: 1, velocity: 3)
        precondition(abs(flick.position(at: 0) - 0.4) < 0.0001, "the glide starts where the finger let go")
        precondition(flick.initialVelocity == 3, "it keeps the finger's speed")
        let early = flick.position(at: 1.0 / 120.0) - 0.4
        precondition(abs(early - 3.0 / 120.0) < 0.004, "the first frame moves at about the finger's speed")
        var previous = flick.position(at: 0)
        var landedAt: Double?
        for frame in 1...120 {
            let t = Double(frame) / 120
            let x = flick.position(at: t)
            precondition(x >= previous - 0.000001, "it never moves backward")
            precondition(x <= 1 + 0.000001, "it never passes the target")
            previous = x
            if landedAt == nil, flick.isFinished(at: t, viewportWidth: width) { landedAt = t }
        }
        precondition((0.6...1.0).contains(landedAt ?? 9), "a week glide settles in about 0.6-0.9 s, got \(String(describing: landedAt))")
        let mostOfTheWay = flick.position(at: 0.35)
        precondition(mostOfTheWay > 0.4 + 0.6 * 0.85, "most of the motion happens in the first third of a second")

        // A very fast flick keeps its speed and stiffens its own glide, so
        // it still cannot overshoot.
        let fast = CircularWeekGlide(from: 0.8, to: 1, velocity: 40)
        precondition(fast.initialVelocity == 40)
        precondition(abs(fast.stiffness - 200) < 0.001)
        var lastFast = fast.position(at: 0)
        for frame in 0...240 {
            let x = fast.position(at: Double(frame) / 240)
            precondition(x <= 1 + 0.000001 && x >= lastFast - 0.000001)
            lastFast = x
        }
        precondition(CircularWeekGlide(from: 0.4, to: 1, velocity: 3).stiffness == CircularWeekGlide.baseStiffness)

        // Speed pointing away from the target is dropped, so the page does
        // not first move the wrong way. Backward glides mirror forward ones.
        let away = CircularWeekGlide(from: 0.4, to: 0, velocity: 2)
        precondition(away.initialVelocity == 0)
        precondition(away.position(at: 0.05) < 0.4)
        let backward = CircularWeekGlide(from: -0.3, to: -1, velocity: -4)
        precondition(backward.initialVelocity == -4)
        for frame in 0...120 { precondition(backward.position(at: Double(frame) / 120) >= -1 - 0.000001) }

        // Zero distance is finished at once; the time cap always ends a glide.
        precondition(CircularWeekGlide(from: 2, to: 2, velocity: 5).isFinished(at: 0, viewportWidth: width))
        precondition(flick.isFinished(at: CircularWeekGlide.maximumDuration, viewportWidth: width))

        // A second flick from 0.8 while gliding to week 1 goes to week 2.
        precondition(CircularWeekCarouselPolicy.releaseTarget(.snapWeek(target: 1), startPosition: 0.8, interruptedTarget: 1) == 2)
        precondition(CircularWeekCarouselPolicy.releaseTarget(.snapWeek(target: -1), startPosition: -0.8, interruptedTarget: -1) == -2)
        // Without an interrupted snap, or flicking back the other way, the
        // decision stands.
        precondition(CircularWeekCarouselPolicy.releaseTarget(.snapWeek(target: 1), startPosition: 0.8, interruptedTarget: nil) == 1)
        precondition(CircularWeekCarouselPolicy.releaseTarget(.snapWeek(target: 0), startPosition: 0.8, interruptedTarget: 1) == 0)
        // A flick already past the interrupted target keeps its own week.
        precondition(CircularWeekCarouselPolicy.releaseTarget(.snapWeek(target: 2), startPosition: 1.2, interruptedTarget: 1) == 2)
        // Slow drags keep their day position.
        precondition(CircularWeekCarouselPolicy.releaseTarget(.settle(position: 6.0 / 7.0), startPosition: 0.8, interruptedTarget: 1) == 6.0 / 7.0)
        print("CircularWeekGlide tests passed")
    }
}
