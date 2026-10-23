import SwiftUI

@main enum CalendarControlPaletteTests {
    static func main() {
        let blue = RGBColor(hex: "#3E6491")!, beige = RGBColor(hex: "#F7F4D5")!
        for scheme in [ColorScheme.light, .dark] {
            let palette = CalendarBackgroundPolicy.controlPalette(selectedBackground: .system,
                temporalBackground: .seaBlueBeige, systemColorScheme: scheme)!
            precondition(palette.accent == (scheme == .light ? blue : beige))
            precondition(palette.onAccent == (scheme == .light ? beige : blue))
            let lightSheet = palette.onSystemSurface(.light)
            let darkSheet = palette.onSystemSurface(.dark)
            precondition(lightSheet.accent == blue && lightSheet.onAccent == beige)
            precondition(darkSheet.accent == beige && darkSheet.onAccent == blue)
        }
        let green = CalendarBackgroundPolicy.controlPalette(selectedBackground: .system,
            temporalBackground: .darkGreenMossGreen, systemColorScheme: .dark)!
        precondition(green.accent == RGBColor(hex: "#839958")!)
        precondition(green.onAccent == RGBColor(hex: "#0A3323")!)
        let ordinary = CalendarBackgroundPolicy.controlPalette(selectedBackground: .beige,
            temporalBackground: .seaBlueBeige, systemColorScheme: .dark)!
        precondition(ordinary.accent == RGBColor(hex: "#839958")! && ordinary.onAccent == beige,
            "A manually chosen ordinary background overrides the temporal pair")
        precondition(CalendarBackgroundPolicy.controlPalette(selectedBackground: .system,
            temporalBackground: .off, systemColorScheme: .light) == nil)
        for background in AppBackgroundChoice.allCases where background != .system {
            for scheme in [ColorScheme.light, .dark] {
                let palette = CalendarBackgroundPolicy.controlPalette(selectedBackground: background,
                    temporalBackground: .off, systemColorScheme: scheme)!
                let sheet = palette.onSystemSurface(scheme)
                precondition(scheme == .light
                    ? sheet.accent.relativeLuminance <= sheet.onAccent.relativeLuminance
                    : sheet.accent.relativeLuminance >= sheet.onAccent.relativeLuminance)
            }
        }
        print("PASS: Calendar controls reuse existing pairs, adapt to sheet surface and preserve system fallback")
    }
}
