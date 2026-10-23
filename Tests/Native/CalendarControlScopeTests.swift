import AppKit
import SwiftUI
@testable import DayTimeline

@MainActor @main enum CalendarControlScopeTests {
    static func main() {
        _ = NSApplication.shared
        Task { @MainActor in
            do {
                let system = try await render(themed: false, calendar: false)
                let tasks = try await render(themed: true, calendar: false)
                let calendar = try await render(themed: true, calendar: true)
                var tasksDifference = 0.0, calendarDifference = 0.0
                for y in 258..<285 { for x in 335..<405 {
                    tasksDifference += distance(pixel(system, x, y), pixel(tasks, x, y))
                    calendarDifference += distance(pixel(system, x, y), pixel(calendar, x, y))
                } }
                guard tasksDifference < 1 else { throw failure("Calendar appearance must not recolor Tasks' shared Memo editor (delta \(tasksDifference))") }
                guard calendarDifference > 30 else { throw failure("The same Memo editor must adopt the palette when presented inside Calendar") }
                print("PASS: shared Memo editor preserves Tasks controls and adopts Calendar controls only in Calendar context")
                exit(0)
            } catch { print("FAIL: \(error)"); exit(1) }
        }
        NSApplication.shared.run()
    }
    static func render(themed: Bool, calendar: Bool) async throws -> NSBitmapImageRep {
        let defaults = UserDefaults(suiteName: "DayTimeline.PaletteScopeTests.\(UUID())")!
        defaults.set(themed ? TimelineTemporalBackgroundChoice.darkGreenMossGreen.rawValue : TimelineTemporalBackgroundChoice.off.rawValue,
            forKey: CustomAppearancePreferences.temporalBackgroundChoiceKey)
        defaults.set(AppBackgroundChoice.system.rawValue, forKey: CustomAppearancePreferences.backgroundChoiceKey)
        let memo = TinyTaskEditSheet(title: "Private Memo", initialTitle: "Private Memo", initialTargetDate: nil,
            initialTargetTime: nil, initialRemindAt: nil, onCancel: {}, onSave: { _, _, _, _, _, _, _ in })
        let host = NSHostingView(rootView: memo.frame(width: 420, height: 300)
            .calendarControlTint(isEnabled: calendar).defaultAppStorage(defaults).environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 420, height: 300),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host; window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        try await Task.sleep(for: .milliseconds(200))
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }
    static func pixel(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) -> NSColor {
        let scale = Double(image.pixelsWide) / 420
        return image.colorAt(x: Int(Double(x) * scale), y: Int(Double(y) * scale))!.usingColorSpace(.sRGB)!
    }
    static func distance(_ a: NSColor, _ b: NSColor) -> Double {
        abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
    }
    static func failure(_ message: String) -> NSError { NSError(domain: "CalendarScope", code: 1,
        userInfo: [NSLocalizedDescriptionKey: message]) }
}
