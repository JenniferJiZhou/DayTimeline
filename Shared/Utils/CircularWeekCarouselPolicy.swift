import CoreGraphics

enum WeekGestureAxis: Equatable {
    case undetermined
    case horizontal
    case vertical
}

enum CircularWeekSnapDecision: Equatable {
    case settle(position: CGFloat)
    case snapWeek(target: Int)
}

struct CircularWeekWindow: Equatable {
    let anchorIndex: Int
    let fraction: CGFloat

    var liveIndices: [Int] {
        [anchorIndex - 1, anchorIndex, anchorIndex + 1]
    }
}

enum CircularWeekCarouselPolicy {
    static let intentDistance: CGFloat = 8
    static let horizontalDominance: CGFloat = 1.15
    static let snapVelocity: CGFloat = 0.65
    static let daysPerWeek: CGFloat = 7

    static func axis(totalX: CGFloat, totalY: CGFloat) -> WeekGestureAxis {
        guard hypot(totalX, totalY) >= intentDistance else {
            return .undetermined
        }

        return abs(totalX) >= abs(totalY) * horizontalDominance
            ? .horizontal
            : .vertical
    }

    static func window(for position: CGFloat) -> CircularWeekWindow {
        let anchor = Int(floor(position))
        return CircularWeekWindow(
            anchorIndex: anchor,
            fraction: position - CGFloat(anchor)
        )
    }

    static func logicalPosition(
        startPosition: CGFloat,
        physicalTranslationX: CGFloat,
        viewportWidth: CGFloat
    ) -> CGFloat {
        guard viewportWidth > 0 else { return startPosition }
        return startPosition - physicalTranslationX / viewportWidth
    }

    static func logicalVelocity(
        physicalVelocityX: CGFloat,
        viewportWidth: CGFloat
    ) -> CGFloat {
        guard viewportWidth > 0 else { return 0 }
        return -physicalVelocityX / viewportWidth
    }

    static func nearestDayPosition(to position: CGFloat) -> CGFloat {
        (position * daysPerWeek).rounded() / daysPerWeek
    }

    static func release(
        position: CGFloat,
        startPosition: CGFloat,
        velocityX: CGFloat,
        velocityY: CGFloat,
        direction: HorizontalWeekDirection? = nil
    ) -> CircularWeekSnapDecision {
        guard abs(velocityX) >= snapVelocity,
              abs(velocityX) >= abs(velocityY) * horizontalDominance
        else {
            // The final velocity can be zero after a pause. Prefer the last
            // deliberate movement retained by the gesture host.
            let displacement = position - startPosition
            let resolvedDirection = direction ?? (abs(displacement) > 0.00000001
                ? (displacement > 0 ? .later : .earlier)
                : nil)
            let dayPosition = position * daysPerWeek
            let nearest = dayPosition.rounded()
            guard abs(dayPosition - nearest) > 0.00000001,
                  let resolvedDirection else {
                return .settle(position: nearest / daysPerWeek)
            }
            let target = resolvedDirection == .later ? ceil(dayPosition) : floor(dayPosition)
            return .settle(position: target / daysPerWeek)
        }

        let target = velocityX > 0
            ? Int(floor(startPosition)) + 1
            : Int(ceil(startPosition)) - 1
        return .snapWeek(target: target)
    }
}

enum CircularWeekSlotAssignment {
    /// Which old host slot each new page should take, followed by the slots
    /// left over. A page that was already on screen keeps its host, so only
    /// the genuinely new week is re-rendered. Matching in one pass let an
    /// unmatched page take a host another page still needed, which rebuilt
    /// all three weeks when moving to an earlier week.
    static func sourceSlots(previous: [Int], next: [Int], slotCount: Int = 3) -> [Int] {
        var assigned = [Int?](repeating: nil, count: next.count)
        var free = Array(0..<slotCount)
        for (index, page) in next.enumerated() {
            guard let slot = previous.firstIndex(of: page),
                  slot < slotCount,
                  let freeIndex = free.firstIndex(of: slot) else { continue }
            assigned[index] = slot
            free.remove(at: freeIndex)
        }
        for index in assigned.indices where assigned[index] == nil {
            assigned[index] = free.removeFirst()
        }
        return assigned.compactMap { $0 } + free
    }
}

/// Keeps a snap's completion from acting after a newer swipe took over.
/// Without it, a swipe started during the snap was reset by the old
/// completion (and, on the Mac, had to travel the intent distance again),
/// which reads as a stutter when flicking through weeks quickly.
struct CircularWeekSettleArbiter {
    private var generation = 0
    private var settlingGeneration: Int?
    private var settlingTarget: CGFloat?
    private var interruptedTarget: CGFloat?

    var isSettling: Bool { settlingGeneration != nil }

    /// Starts a snap to `target`; pass the token to `finish(_:)` when it lands.
    mutating func begin(target: CGFloat) -> Int {
        generation &+= 1
        settlingGeneration = generation
        settlingTarget = target
        interruptedTarget = nil
        return generation
    }

    /// Returns whether the completion for `token` should still run.
    mutating func finish(_ token: Int) -> Bool {
        guard settlingGeneration == token else { return false }
        settlingGeneration = nil
        settlingTarget = nil
        return true
    }

    /// A new horizontal swipe took over; the in-flight snap's completion is
    /// ignored from now on, and its target is kept for that swipe's release.
    mutating func interrupt() {
        guard settlingGeneration != nil else { return }
        interruptedTarget = settlingTarget
        settlingGeneration = nil
        settlingTarget = nil
    }

    /// The target of the snap the current swipe interrupted, once.
    mutating func takeInterruptedTarget() -> CGFloat? {
        defer { interruptedTarget = nil }
        return interruptedTarget
    }
}

/// The motion after release: it starts at the finger's speed and slows
/// smoothly into the target (a critically damped spring), so the page glides
/// instead of snapping in a fixed time. Positions are in weeks.
struct CircularWeekGlide: Equatable {
    /// How quickly an ordinary glide closes in: most of the way in about a
    /// third of a second, fully settled in about 0.6-0.9 s.
    static let baseStiffness: CGFloat = 10
    static let maximumDuration: CFTimeInterval = 1.2

    let start: CGFloat
    let target: CGFloat
    /// Starting speed in weeks per second; speed pointing away from the
    /// target is dropped so the page never first moves the wrong way.
    let initialVelocity: CGFloat
    /// A flick faster than the base spring could absorb without passing the
    /// target stiffens its own glide instead of losing speed at release.
    let stiffness: CGFloat

    init(from start: CGFloat, to target: CGFloat, velocity: CGFloat) {
        self.start = start
        self.target = target
        let distance = target - start
        let sign: CGFloat = distance >= 0 ? 1 : -1
        let towardTarget = distance == 0 ? 0 : max(velocity * sign, 0)
        initialVelocity = towardTarget * sign
        stiffness = distance == 0
            ? Self.baseStiffness
            : max(Self.baseStiffness, towardTarget / abs(distance))
    }

    func position(at elapsed: CFTimeInterval) -> CGFloat {
        let t = CGFloat(max(elapsed, 0))
        let offset = start - target
        let k = stiffness
        return target + (offset + (initialVelocity + k * offset) * t) * exp(-k * t)
    }

    /// Done once the page is within half a point of the target.
    func isFinished(at elapsed: CFTimeInterval, viewportWidth: CGFloat) -> Bool {
        guard elapsed < Self.maximumDuration, viewportWidth > 0 else { return true }
        return abs(position(at: elapsed) - target) * viewportWidth < 0.5
    }
}

extension CircularWeekCarouselPolicy {
    /// Where a release goes. When its swipe interrupted a snap that was still
    /// heading the same way, a week flick goes one week past that snap's
    /// target instead of stopping on it, so a quick second flick always
    /// advances. Slow drags, and swipes the other way, keep their decision.
    static func releaseTarget(
        _ decision: CircularWeekSnapDecision,
        startPosition: CGFloat,
        interruptedTarget: CGFloat?
    ) -> CGFloat {
        switch decision {
        case let .settle(position):
            return position
        case let .snapWeek(target):
            let own = CGFloat(target)
            guard let interruptedTarget else { return own }
            if own > startPosition, interruptedTarget > startPosition {
                return max(own, interruptedTarget.rounded(.down) + 1)
            }
            if own < startPosition, interruptedTarget < startPosition {
                return min(own, interruptedTarget.rounded(.up) - 1)
            }
            return own
        }
    }
}

extension CircularWeekCarouselPolicy {
    /// The week the three live pages are centred on. At rest it is the week
    /// the page settled on, so both neighbours are ready before the next
    /// swipe in either direction. While moving it changes only when the two
    /// weeks on screen would leave the window, so an ordinary swipe never
    /// swaps pages mid-gesture. (Following floor(position) instead swapped
    /// pages as soon as a swipe toward an earlier week began.)
    static func windowCenter(current: Int, position: CGFloat, settled: Bool) -> Int {
        if settled { return Int(position.rounded()) }
        let leading = Int(floor(position))
        if leading >= current - 1, leading <= current { return current }
        // Keep the spare page on the side the page is moving toward.
        return leading < current - 1 ? leading : leading + 1
    }

    static func liveIndices(center: Int) -> [Int] {
        [center - 1, center, center + 1]
    }
}
