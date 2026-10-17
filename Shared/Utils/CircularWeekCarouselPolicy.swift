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

/// Keeps a snap animation's completion from acting after a newer swipe took
/// over. Without it, a swipe started during the 0.2-second snap was reset by
/// the old completion (and, on the Mac, had to travel the intent distance
/// again), which reads as a stutter when flicking through weeks quickly.
struct CircularWeekSettleArbiter {
    private var generation = 0
    private var settlingGeneration: Int?

    var isSettling: Bool { settlingGeneration != nil }

    /// Starts a snap; pass the token to `finish(_:)` from its completion.
    mutating func begin() -> Int {
        generation &+= 1
        settlingGeneration = generation
        return generation
    }

    /// Returns whether the completion for `token` should still run.
    mutating func finish(_ token: Int) -> Bool {
        guard settlingGeneration == token else { return false }
        settlingGeneration = nil
        return true
    }

    /// A new horizontal swipe took over; the in-flight snap's completion is
    /// ignored from now on.
    mutating func interrupt() {
        settlingGeneration = nil
    }
}
