import Foundation

// The category managers and the appearance editor save straight to the model
// context. CalendarStore keeps value copies of categories, so Settings must
// reload it when each of those sheets closes or the calendar keeps showing old
// names and colours.
@main
enum SettingsCategoryReloadSourceTests {
    static func main() throws {
        let settings = try String(contentsOfFile: "Views/SettingsView.swift", encoding: .utf8)
        for flag in ["isShowingLifeCategoryManager", "isShowingDeadlineCategoryManager", "isShowingCustomAppearance"] {
            let pattern = #"\.sheet\(\s*isPresented:\s*\$"# + flag
                + #"\s*,\s*onDismiss:\s*\{\s*store\.refreshFromPersistentStore\(\)\s*\}"#
            precondition(settings.range(of: pattern, options: .regularExpression) != nil,
                         "the \(flag) sheet must reload CalendarStore on dismiss")
        }
        print("ok")
    }
}
