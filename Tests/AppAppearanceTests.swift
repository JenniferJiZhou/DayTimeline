import SwiftUI

@main
enum AppAppearanceTests {
    static func main() {
        assert(AppAppearance.allCases == [.system, .light, .dark])
        assert(AppAppearance.system.rawValue == "system")
        assert(AppAppearance.light.rawValue == "light")
        assert(AppAppearance.dark.rawValue == "dark")
        assert(AppAppearance.system.displayName == "System")
        assert(AppAppearance.light.displayName == "Light")
        assert(AppAppearance.dark.displayName == "Dark")
        assert(AppAppearance.system.preferredColorScheme == nil)
        assert(AppAppearance.light.preferredColorScheme == .light)
        assert(AppAppearance.dark.preferredColorScheme == .dark)
    }
}
