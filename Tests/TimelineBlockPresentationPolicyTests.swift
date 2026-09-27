import CoreGraphics
import Foundation

@main
enum TimelineBlockPresentationPolicyTests {
    static func main() {
        assert(TimelineBlockPresentationPolicy.titleLineLimit(forHeight: 24) == 1)
        assert(TimelineBlockPresentationPolicy.titleLineLimit(forHeight: 76) == 2)
        assert(TimelineBlockPresentationPolicy.titleLineLimit(forHeight: 104) == 3)

        assert(!TimelineBlockPresentationPolicy.showsTime(forHeight: 24))
        assert(TimelineBlockPresentationPolicy.showsTime(forHeight: 38))

        assert(!TimelineBlockPresentationPolicy.showsLocation(forHeight: 75))
        assert(TimelineBlockPresentationPolicy.showsLocation(forHeight: 76))

        let expected: [(AppBackgroundChoice, Double, Double)] = [
            (.system, 0.66, 0.45),
            (.darkGreen, 0.74, 0.53),
            (.mossGreen, 0.63, 0.42),
            (.beige, 0.63, 0.42),
            (.rosyBrown, 0.70, 0.49),
            (.midnightGreen, 0.74, 0.53),
            (.neonNavy, 0.74, 0.53),
            (.boneWhite, 0.63, 0.42),
            (.blackArmor, 0.74, 0.53),
            (.demitasse, 0.70, 0.49),
            (.darkSoul, 0.71, 0.50),
        ]

        for (background, actual, planned) in expected {
            assert(
                TimelineBlockPresentationPolicy.backgroundOpacity(
                    state: .actual,
                    background: background
                ) == actual
            )
            assert(
                TimelineBlockPresentationPolicy.backgroundOpacity(
                    state: .planned,
                    background: background
                ) == planned
            )
            assert(actual > planned)
        }

        assert(
            TimelineBlockPresentationPolicy.backgroundOpacity(
                state: .actual,
                background: .darkGreen
            ) == TimelineBlockPresentationPolicy.backgroundOpacity(
                state: .actual,
                background: .neonNavy
            )
        )
        assert(
            TimelineBlockPresentationPolicy.backgroundOpacity(
                state: .planned,
                background: .midnightGreen
            ) == TimelineBlockPresentationPolicy.backgroundOpacity(
                state: .planned,
                background: .blackArmor
            )
        )
        assert(
            TimelineBlockPresentationPolicy.backgroundOpacity(
                state: .planned,
                background: .neonNavy
            ) == TimelineBlockPresentationPolicy.backgroundOpacity(
                state: .planned,
                background: .blackArmor
            )
        )
    }
}
