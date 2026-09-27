import CoreGraphics
import Foundation

@main
enum SessionSurfacePresentationTests {
    static func main() {
        assert(
            TimelineBlockPresentationPolicy.surfaceDetail(
                forHeight: 18,
                reduceTransparency: false
            ) == .minimal
        )
        assert(
            TimelineBlockPresentationPolicy.surfaceDetail(
                forHeight: 40,
                reduceTransparency: false
            ) == .gradient
        )
        assert(
            TimelineBlockPresentationPolicy.surfaceDetail(
                forHeight: 76,
                reduceTransparency: false
            ) == .full
        )
        assert(
            TimelineBlockPresentationPolicy.surfaceDetail(
                forHeight: 120,
                reduceTransparency: true
            ) == .gradient
        )

        let first = TimelineBlockPresentationPolicy.textureParameters(for: "actual-123")
        let repeated = TimelineBlockPresentationPolicy.textureParameters(for: "actual-123")
        let different = TimelineBlockPresentationPolicy.textureParameters(for: "actual-456")
        assert(first == repeated)
        assert(first != different)
        assert((0...1).contains(first.primaryX))
        assert((0...1).contains(first.primaryY))
        assert((0...1).contains(first.secondaryX))
        assert((0...1).contains(first.secondaryY))

        let white = RGBColor(hex: "#FFFFFF")!
        let black = RGBColor(hex: "#000000")!
        assert(white.composited(over: black, opacity: 0.5) == RGBColor(red: 0.5, green: 0.5, blue: 0.5))
        assert(
            TimelineBlockPresentationPolicy.foregroundTone(
                categoryRGB: white,
                opacity: 1,
                canvasRGB: black
            ) == .dark
        )

        assert(
            TimelineBlockPresentationPolicy.foregroundTone(
                categoryRGB: black,
                opacity: 1,
                canvasRGB: white
            ) == .light
        )

        let teal = RGBColor(hex: "#2B7378")!
        let boneWhite = RGBColor(hex: "#D6D1C0")!
        let midnightGreen = RGBColor(hex: "#105666")!
        assert(
            TimelineBlockPresentationPolicy.foregroundTone(
                categoryRGB: teal,
                opacity: 0.42,
                canvasRGB: boneWhite
            ) == .dark
        )
        assert(
            TimelineBlockPresentationPolicy.foregroundTone(
                categoryRGB: teal,
                opacity: 0.42,
                canvasRGBs: [midnightGreen, boneWhite]
            ) == .dark
        )
        assert(
            TimelineBlockPresentationPolicy.foregroundRGB(
                categoryRGB: teal,
                opacity: 0.42,
                backgrounds: [.mossGreen]
            ) == RGBColor(hex: "#105666")
        )
        assert(
            TimelineBlockPresentationPolicy.foregroundRGB(
                categoryRGB: teal,
                opacity: 0.42,
                backgrounds: [.boneWhite]
            ) == RGBColor(hex: "#000000")
        )
    }
}
