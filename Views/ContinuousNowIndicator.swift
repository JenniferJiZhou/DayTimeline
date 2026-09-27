import SwiftUI

/// Cached digit outlines shared by Day, Week and Compare; no extra timer or animation.
struct ContinuousNowIndicator: View {
    let time: String
    var digitScale: CGFloat = 1
    static let baseline: CGFloat = 28
    static let height: CGFloat = 32
    static let orange = Color(red: 1, green: 121.0 / 255, blue: 0)

    var body: some View {
        ContinuousNowLine(time: time, digitScale: digitScale)
            .stroke(Self.orange, style: StrokeStyle(lineWidth: 2.05, lineCap: .round, lineJoin: .round))
            .frame(height: Self.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Current time \(time)")
            .allowsHitTesting(false)
    }
}

struct ContinuousNowLine: Shape {
    let time: String
    var digitScale: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let width = max(0, rect.width - 2.05)
        let glyphWidth = time.reduce(CGFloat.zero) { $0 + ($1 == ":" ? 10 : 18) }
        let tailWidth = 24 * digitScale
        let scale = min(1.1 * digitScale, max(0, (width - tailWidth) / max(glyphWidth, 1)))
        let start = max(0, width - tailWidth - glyphWidth * scale)
        let baseline = ContinuousNowIndicator.baseline
        var result = Path()
        result.move(to: CGPoint(x: 0, y: baseline))
        // Fixed gentle curves keep the handwritten stroke stable during scrolling.
        if start > 350 {
            // Long Day/Compare lines need local bends rather than one stretched wave.
            let count = Int(ceil(start / 155))
            let segment = start / CGFloat(count)
            let amplitudes: [CGFloat] = [-2.8, 2.1, -2.4, 2.7, -1.9]
            for index in 0..<count {
                let left = CGFloat(index) * segment
                let amplitude = amplitudes[index % amplitudes.count]
                result.addCurve(to: CGPoint(x: left + segment, y: baseline),
                                control1: CGPoint(x: left + segment * 0.28, y: baseline + amplitude),
                                control2: CGPoint(x: left + segment * 0.73, y: baseline + amplitude * 0.85))
            }
        } else {
            let bend = min(1.5, start * 0.012)
            result.addCurve(to: CGPoint(x: start * 0.52, y: baseline - bend * 0.3),
                            control1: CGPoint(x: start * 0.18, y: baseline - bend),
                            control2: CGPoint(x: start * 0.34, y: baseline - bend))
            result.addCurve(to: CGPoint(x: start, y: baseline),
                            control1: CGPoint(x: start * 0.7, y: baseline + bend),
                            control2: CGPoint(x: start * 0.88, y: baseline + bend * 0.6))
        }
        var x = start
        for character in time {
            let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                             tx: x, ty: baseline - 24 * scale)
            if character == ":" {
                var colon = Path()
                colon.move(to: CGPoint(x: 0, y: 24))
                colon.addLine(to: CGPoint(x: 10, y: 24))
                // Short round-ended strokes form solid punctuation at the same weight.
                for y: CGFloat in [9, 17] {
                    colon.move(to: CGPoint(x: 5, y: y - 0.6))
                    colon.addLine(to: CGPoint(x: 5, y: y + 0.6))
                }
                result.addPath(colon, transform: transform)
                x += 10 * scale
            } else if let glyph = Self.glyphs[character] {
                result.addPath(glyph, transform: transform)
                x += 18 * scale
            }
        }
        result.move(to: CGPoint(x: x, y: baseline))
        result.addCurve(to: CGPoint(x: x + 9 * digitScale, y: baseline - 9 * digitScale),
                        control1: CGPoint(x: x + 5 * digitScale, y: baseline),
                        control2: CGPoint(x: x + 13 * digitScale, y: baseline - 8 * digitScale))
        result.addCurve(to: CGPoint(x: x + 12 * digitScale, y: baseline),
                        control1: CGPoint(x: x + 3 * digitScale, y: baseline - 11 * digitScale),
                        control2: CGPoint(x: x + 3 * digitScale, y: baseline))
        result.addQuadCurve(to: CGPoint(x: width, y: baseline),
                            control: CGPoint(x: (x + 12 * digitScale + width) / 2, y: baseline + 0.7))
        return result
    }

    private static let glyphs: [Character: Path] = [
        "0": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 5, y: 24))
            p.addCurve(to: CGPoint(x: 9, y: 1), control1: CGPoint(x: -1, y: 21), control2: CGPoint(x: 1, y: 1))
            p.addCurve(to: CGPoint(x: 9, y: 24), control1: CGPoint(x: 18, y: 1), control2: CGPoint(x: 18, y: 23))
            p.addCurve(to: CGPoint(x: 3, y: 10), control1: CGPoint(x: 2, y: 25), control2: CGPoint(x: 1, y: 17))
            p.addCurve(to: CGPoint(x: 13, y: 5), control1: CGPoint(x: 5, y: 2), control2: CGPoint(x: 10, y: -1))
            p.addCurve(to: CGPoint(x: 18, y: 24), control1: CGPoint(x: 17, y: 12), control2: CGPoint(x: 17, y: 24))
        },
        "1": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 5, y: 24))
            p.addQuadCurve(to: CGPoint(x: 9, y: 20), control: CGPoint(x: 9, y: 24))
            p.addLine(to: CGPoint(x: 10, y: 2))
            p.addQuadCurve(to: CGPoint(x: 8, y: 3), control: CGPoint(x: 10, y: 0))
            p.addLine(to: CGPoint(x: 3, y: 9))
            p.addQuadCurve(to: CGPoint(x: 4, y: 9), control: CGPoint(x: 2, y: 10))
            p.addLine(to: CGPoint(x: 10, y: 4))
            p.addLine(to: CGPoint(x: 9, y: 20))
            p.addQuadCurve(to: CGPoint(x: 14, y: 24), control: CGPoint(x: 9, y: 24))
            p.addLine(to: CGPoint(x: 18, y: 24))
        },
        "2": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 3, y: 24))
            p.addCurve(to: CGPoint(x: 13, y: 3), control1: CGPoint(x: 11, y: 21), control2: CGPoint(x: 19, y: 10))
            p.addCurve(to: CGPoint(x: 3, y: 7), control1: CGPoint(x: 7, y: -3), control2: CGPoint(x: 0, y: 5))
            p.addCurve(to: CGPoint(x: 12, y: 2), control1: CGPoint(x: 6, y: 10), control2: CGPoint(x: 6, y: 0))
            p.addCurve(to: CGPoint(x: 3, y: 22), control1: CGPoint(x: 23, y: 8), control2: CGPoint(x: 10, y: 17))
            p.addCurve(to: CGPoint(x: 7, y: 22.5), control1: CGPoint(x: -1, y: 26), control2: CGPoint(x: 3, y: 20))
            p.addCurve(to: CGPoint(x: 18, y: 24), control1: CGPoint(x: 11, y: 26.5), control2: CGPoint(x: 15, y: 26))
        },
        "3": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 5, y: 24))
            p.addCurve(to: CGPoint(x: 8, y: 12), control1: CGPoint(x: 20, y: 24), control2: CGPoint(x: 17, y: 12))
            p.addCurve(to: CGPoint(x: 9, y: 1), control1: CGPoint(x: 18, y: 12), control2: CGPoint(x: 19, y: 0))
            p.addQuadCurve(to: CGPoint(x: 2, y: 4), control: CGPoint(x: 3, y: 1))
            p.addQuadCurve(to: CGPoint(x: 4, y: 4), control: CGPoint(x: 2, y: 5))
            p.addCurve(to: CGPoint(x: 13, y: 9), control1: CGPoint(x: 10, y: 0), control2: CGPoint(x: 18, y: 2))
            p.addQuadCurve(to: CGPoint(x: 8, y: 12), control: CGPoint(x: 11, y: 12))
            p.addCurve(to: CGPoint(x: 8, y: 24), control1: CGPoint(x: 19, y: 11), control2: CGPoint(x: 20, y: 24))
            p.addLine(to: CGPoint(x: 18, y: 24))
        },
        "4": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 10, y: 24))
            p.addQuadCurve(to: CGPoint(x: 13, y: 20), control: CGPoint(x: 13, y: 24))
            p.addLine(to: CGPoint(x: 14, y: 2))
            p.addLine(to: CGPoint(x: 12, y: 20))
            p.addQuadCurve(to: CGPoint(x: 14, y: 24), control: CGPoint(x: 12, y: 24))
            p.addQuadCurve(to: CGPoint(x: 13, y: 16), control: CGPoint(x: 12, y: 21))
            p.addLine(to: CGPoint(x: 3, y: 16))
            p.addQuadCurve(to: CGPoint(x: 3, y: 12), control: CGPoint(x: 1, y: 16))
            p.addLine(to: CGPoint(x: 9, y: 1))
            p.move(to: CGPoint(x: 13, y: 24))
            p.addLine(to: CGPoint(x: 18, y: 24))
        },
        "5": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 6, y: 24))
            p.addCurve(to: CGPoint(x: 8, y: 11), control1: CGPoint(x: 20, y: 24), control2: CGPoint(x: 18, y: 10))
            p.addLine(to: CGPoint(x: 3, y: 13))
            p.addLine(to: CGPoint(x: 6, y: 2))
            p.addLine(to: CGPoint(x: 16, y: 2))
            p.addLine(to: CGPoint(x: 6, y: 2))
            p.addLine(to: CGPoint(x: 4, y: 12))
            p.addCurve(to: CGPoint(x: 7, y: 24), control1: CGPoint(x: 20, y: 7), control2: CGPoint(x: 21, y: 24))
            p.addLine(to: CGPoint(x: 18, y: 24))
        },
        "6": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 8, y: 24))
            p.addCurve(to: CGPoint(x: 9, y: 2), control1: CGPoint(x: -2, y: 24), control2: CGPoint(x: 0, y: 7))
            p.addQuadCurve(to: CGPoint(x: 16, y: 3), control: CGPoint(x: 14, y: -1))
            p.addCurve(to: CGPoint(x: 3, y: 16), control1: CGPoint(x: 11, y: -3), control2: CGPoint(x: 3, y: 6))
            p.addCurve(to: CGPoint(x: 16, y: 17), control1: CGPoint(x: 3, y: 27), control2: CGPoint(x: 17, y: 26))
            p.addCurve(to: CGPoint(x: 4, y: 18), control1: CGPoint(x: 15, y: 8), control2: CGPoint(x: 3, y: 11))
            p.addQuadCurve(to: CGPoint(x: 12, y: 24), control: CGPoint(x: 5, y: 24))
            p.addLine(to: CGPoint(x: 18, y: 24))
        },
        "7": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 8, y: 24))
            p.addQuadCurve(to: CGPoint(x: 10, y: 20), control: CGPoint(x: 10, y: 24))
            p.addCurve(to: CGPoint(x: 17, y: 2), control1: CGPoint(x: 10, y: 12), control2: CGPoint(x: 15, y: 5))
            p.addQuadCurve(to: CGPoint(x: 2, y: 2), control: CGPoint(x: 11, y: 0))
            p.addQuadCurve(to: CGPoint(x: 3, y: 3), control: CGPoint(x: 0, y: 3))
            p.addLine(to: CGPoint(x: 16, y: 2))
            p.addCurve(to: CGPoint(x: 10, y: 22), control1: CGPoint(x: 13, y: 8), control2: CGPoint(x: 8, y: 17))
            p.addQuadCurve(to: CGPoint(x: 18, y: 24), control: CGPoint(x: 11, y: 24))
        },
        "8": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 7, y: 24))
            p.addCurve(to: CGPoint(x: 10, y: 11), control1: CGPoint(x: -3, y: 24), control2: CGPoint(x: 1, y: 14))
            p.addCurve(to: CGPoint(x: 9, y: 1), control1: CGPoint(x: 19, y: 7), control2: CGPoint(x: 15, y: 0))
            p.addCurve(to: CGPoint(x: 8, y: 12), control1: CGPoint(x: 0, y: 1), control2: CGPoint(x: 0, y: 8))
            p.addCurve(to: CGPoint(x: 10, y: 24), control1: CGPoint(x: 20, y: 17), control2: CGPoint(x: 19, y: 24))
            p.addLine(to: CGPoint(x: 18, y: 24))
        },
        "9": Path { p in
            p.move(to: CGPoint(x: 0, y: 24))
            p.addLine(to: CGPoint(x: 5, y: 24))
            p.addCurve(to: CGPoint(x: 10, y: 1), control1: CGPoint(x: 18, y: 24), control2: CGPoint(x: 18, y: 3))
            p.addCurve(to: CGPoint(x: 8, y: 14), control1: CGPoint(x: 0, y: -1), control2: CGPoint(x: 0, y: 14))
            p.addCurve(to: CGPoint(x: 12, y: 2), control1: CGPoint(x: 17, y: 14), control2: CGPoint(x: 17, y: 4))
            p.addCurve(to: CGPoint(x: 10, y: 24), control1: CGPoint(x: 18, y: 8), control2: CGPoint(x: 16, y: 24))
            p.addLine(to: CGPoint(x: 18, y: 24))
        }
    ]
}
