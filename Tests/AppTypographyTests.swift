import SwiftUI

@main
enum AppTypographyTests {
    static func main() {
        assert(AppTypography.fontName(for: .text) == "Neucha")
        assert(AppTypography.fontName(for: .number) == "Herculanum")
        assert(AppTypography.fontName(for: .dateHeader) == "Chalkduster")
        assert(AppTypography.chineseFallbackFontName == "LongCang-Regular")
        assert(
            AppTypography.fontPlan(for: .text) == .init(
                primaryName: "Neucha",
                fallbackNames: ["LongCang-Regular"]
            )
        )
        assert(
            AppTypography.fontPlan(for: .dateHeader) == .init(
                primaryName: "Chalkduster",
                fallbackNames: ["LongCang-Regular"]
            )
        )

        // Typography grows by two points without changing SF Symbol sizing.
        assert(AppTypography.adjustedPointSize(11) == 13)
        assert(AppTypography.adjustedPointSize(26) == 28)
        assert(AppTypography.adjustedPointSize(124) == 126)

        // Ordinary Neucha/Long Cang text gets one extra point, while the
        // dedicated number and date-heading roles keep their current sizes.
        assert(AppTypography.adjustedPointSize(11, for: .text) == 14)
        assert(AppTypography.adjustedPointSize(11, for: .number) == 13)
        assert(AppTypography.adjustedPointSize(11, for: .dateHeader) == 13)

        // A date heading keeps one visual voice even when it contains digits.
        assert(AppTypography.role(for: .dateHeader, containsDigits: true) == .dateHeader)
        assert(AppTypography.role(for: .text, containsDigits: true) == .number)
        assert(AppTypography.role(for: .text, containsDigits: false) == .text)
    }
}
