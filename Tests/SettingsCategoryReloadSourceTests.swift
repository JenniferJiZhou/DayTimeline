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
        // The same managers can be opened from the category picker sheets, which
        // have no store; they post a notification that RootView turns into a reload.
        for picker in ["Views/LifeCategoryPickerControl.swift", "Views/DeadlineCategoryPickerControl.swift"] {
            let source = try String(contentsOfFile: picker, encoding: .utf8)
            precondition(source.contains("NotificationCenter.default.post(name: .lifeCategoriesEdited"),
                         "\(picker) must announce category edits when its manager closes")
        }
        let root = try String(contentsOfFile: "Views/RootView.swift", encoding: .utf8)
        let handler = root.range(of: "publisher(for: .lifeCategoriesEdited)").map { String(root[$0.upperBound...].prefix(160)) } ?? ""
        precondition(handler.contains("store.refreshFromPersistentStore()"),
                     "RootView must reload CalendarStore when categories were edited from a picker")
        print("ok")
    }
}
