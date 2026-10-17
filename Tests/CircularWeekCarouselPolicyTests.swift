import CoreGraphics

@main
enum CircularWeekCarouselPolicyTests {
    static func main() {
        assert(CircularWeekCarouselPolicy.release(
            position: 0.02, startPosition: 0, velocityX: 0.10, velocityY: 0
        ) == .settle(position: 1.0 / 7.0), "Small forward drags must advance instead of returning to the nearest day")
        assert(CircularWeekCarouselPolicy.axis(totalX: 7, totalY: 0) == .undetermined)
        assert(CircularWeekCarouselPolicy.axis(totalX: 12, totalY: 5) == .horizontal)
        assert(CircularWeekCarouselPolicy.axis(totalX: 9, totalY: 8) == .vertical)
        assert(CircularWeekCarouselPolicy.axis(totalX: 10, totalY: 10) == .vertical)

        let positive = CircularWeekCarouselPolicy.window(for: 12.35)
        assert(positive.anchorIndex == 12)
        assert(abs(positive.fraction - 0.35) < 0.0001)
        assert(positive.liveIndices == [11, 12, 13])

        let negative = CircularWeekCarouselPolicy.window(for: -0.20)
        assert(negative.anchorIndex == -1)
        assert(abs(negative.fraction - 0.80) < 0.0001)
        assert(negative.liveIndices == [-2, -1, 0])

        assert(abs(CircularWeekCarouselPolicy.logicalPosition(
            startPosition: 2,
            physicalTranslationX: 140,
            viewportWidth: 700
        ) - 1.8) < 0.0001)
        assert(abs(CircularWeekCarouselPolicy.logicalPosition(
            startPosition: 2,
            physicalTranslationX: -140,
            viewportWidth: 700
        ) - 2.2) < 0.0001)

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4,
            velocityX: 0.40,
            velocityY: 0.05
        ) == .settle(position: 31.0 / 7.0))

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4,
            velocityX: 0.64,
            velocityY: 0.05
        ) == .settle(position: 31.0 / 7.0))

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4,
            velocityX: 0.65,
            velocityY: 0.05
        ) == .snapWeek(target: 5))

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4,
            velocityX: 0.80,
            velocityY: 0.05
        ) == .snapWeek(target: 5))

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4,
            velocityX: -0.80,
            velocityY: 0.05
        ) == .snapWeek(target: 3))

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4.35,
            velocityX: -0.80,
            velocityY: 0.05
        ) == .snapWeek(target: 4))

        assert(CircularWeekCarouselPolicy.release(
            position: 4,
            startPosition: 4,
            velocityX: -0.80,
            velocityY: 0.05
        ) == .snapWeek(target: 3))

        assert(CircularWeekCarouselPolicy.release(
            position: 4.35,
            startPosition: 4,
            velocityX: 0.80,
            velocityY: 0.80
        ) == .settle(position: 31.0 / 7.0))

        assert(CircularWeekCarouselPolicy.release(
            position: -0.20,
            startPosition: 0,
            velocityX: 0.10,
            velocityY: 0
        ) == .settle(position: -2.0 / 7.0))

        assert(CircularWeekCarouselPolicy.release(
            position: 0.02, startPosition: 0, velocityX: 0, velocityY: 0, direction: .later
        ) == .settle(position: 1.0 / 7.0), "Pausing before release must preserve forward intent")
        assert(CircularWeekCarouselPolicy.release(
            position: 0.10, startPosition: 0, velocityX: 0, velocityY: 0, direction: .earlier
        ) == .settle(position: 0), "Reversing near release must use the last direction")
        assert(CircularWeekCarouselPolicy.release(
            position: -0.02, startPosition: 0, velocityX: -0.1, velocityY: 0, direction: .earlier
        ) == .settle(position: -1.0 / 7.0))
        assert(CircularWeekCarouselPolicy.release(
            position: -0.02, startPosition: -1.0 / 7.0, velocityX: 0.1, velocityY: 0, direction: .later
        ) == .settle(position: 0), "Forward motion across the previous week must snap toward the current week")
        assert(CircularWeekCarouselPolicy.release(
            position: 1.0 / 7.0, startPosition: 0, velocityX: 0.1, velocityY: 0, direction: .later
        ) == .settle(position: 1.0 / 7.0), "Already aligned positions must not skip another day")
        assert(CircularWeekCarouselPolicy.release(
            position: 0, startPosition: 0, velocityX: 0, velocityY: 0
        ) == .settle(position: 0), "No movement must leave the selected day unchanged")

        for index in -100...100 {
            let window = CircularWeekCarouselPolicy.window(
                for: CGFloat(index) + 0.4
            )
            assert(window.liveIndices.count == 3)
            assert(window.liveIndices == [index - 1, index, index + 1])
        }
    }
}
