import AppKit
import SwiftData
import SwiftUI
@testable import DayTimeline

/// Real, offscreen Habits rendering. A mixed-height lazy header must not move
/// today's cells or check-in dots away from the pinned date row.
@MainActor @main enum HabitGridAlignmentTests {
    static func main() {
        setbuf(stdout, nil)
        _ = NSApplication.shared
        Task { @MainActor in
            do {
                try await runTest()
                exit(0)
            } catch {
                print("FAIL: \(error)")
                exit(1)
            }
        }
        NSApplication.shared.run()
    }

    static func runTest() async throws {
        let container = try ModelContainer(for: PersistedHabit.self, PersistedHabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let clock = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 18, hour: 12))!
        let today = HabitDay(key: "2026-10-18")!
        let store = HabitStore(modelContainer: container, now: { clock })
        let initialWindow = HabitDatePolicy.initialWindow(today: today)
        store.load(window: initialWindow)
        let habit = try store.createHabit(title: "早睡", colorHex: "#E5675A")
        for key in ["2026-10-16", "2026-10-17", "2026-10-18"] {
            try store.checkIn(habitID: habit.id, day: HabitDay(key: key)!)
        }
        let root = HabitGridView(store: store, today: today, scrollToTodayToken: 0,
            onExtendBackward: {}, onExtendForward: {}, onVisibleDaysChange: { _, _ in })
        let host = NSHostingView(rootView: root.environment(\.colorScheme, .dark).accentColor(.blue).background(.black))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 500),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        // Run the normal window lifecycle without covering the user's apps.
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFront(nil)
        await settle(host)
        _ = try verify(host, stage: "initial", dotX: 100)

        let scroll = descendants(host).compactMap { $0 as? NSScrollView }.first!
        scroll.contentView.scroll(to: CGPoint(x: 0, y: scroll.contentView.bounds.minY + 44))
        scroll.reflectScrolledClipView(scroll.contentView)
        await settle(host)
        _ = try verify(host, stage: "vertical", dotX: 100)

        for index in 1...11 { try store.createHabit(title: "Habit \(index)", colorHex: "#4CAF6A") }
        await settle(host)
        scroll.contentView.scroll(to: CGPoint(x: 24, y: scroll.contentView.bounds.minY))
        scroll.reflectScrolledClipView(scroll.contentView)
        await settle(host)
        _ = try verify(host, stage: "horizontal", dotX: 76)

        window.setContentSize(CGSize(width: 880, height: 620))
        await settle(host)
        let beforePrependY = try verify(host, stage: "resize", dotX: nil)

        store.load(window: HabitDatePolicy.extendedBackward(initialWindow))
        await settle(host)
        let afterPrependY = try verify(host, stage: "prepend", dotX: nil)
        precondition(abs(beforePrependY - afterPrependY) <= 1,
            "prepending dates must preserve the visible row's screen position")
        precondition(store.completedEntry(habitID: habit.id, day: today) != nil)
        window.orderOut(nil)
        window.contentView = nil
        print("PASS: actual Habits date/cell/highlight/dot alignment after initial positioning, two-axis scroll, resize and prepending days")
    }

    static func settle<Content: View>(_ view: NSHostingView<Content>) async {
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(30))
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
        }
    }

    static func verify(_ host: NSView, stage: String, dotX: CGFloat?) throws -> CGFloat {
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
        if let directory = ProcessInfo.processInfo.environment["HABIT_ALIGNMENT_ARTIFACTS"], !directory.isEmpty {
            try bitmap.representation(using: .png, properties: [:])!.write(
                to: URL(fileURLWithPath: directory).appendingPathComponent("\(stage).png"))
        }
        let blue: (NSColor) -> Bool = { color in
            color.blueComponent > color.redComponent + 0.04
                && color.blueComponent > color.greenComponent + 0.02
        }
        guard let dateBand = bands(bitmap, x: Int(58 * scale), matching: blue).max(by: { $0.count < $1.count }),
              let cellBand = bands(bitmap, x: Int(300 * scale), matching: blue).max(by: { $0.count < $1.count })
        else { preconditionFailure("\(stage): today's date and body highlight must both be visible") }
        let dateY = CGFloat(dateBand.lowerBound + dateBand.upperBound - 1) / (2 * scale)
        let cellY = CGFloat(cellBand.lowerBound + cellBand.upperBound - 1) / (2 * scale)
        precondition(abs(dateY - cellY) <= 1,
            "\(stage): date and cell rows must align; date center=\(dateY), cell center=\(cellY)")
        if let dotX {
            let coral: (NSColor) -> Bool = { $0.redComponent > 0.5
                && $0.redComponent > $0.greenComponent * 1.5
                && $0.redComponent > $0.blueComponent * 1.5 }
            let dots = bands(bitmap, x: Int(dotX * scale), matching: coral)
                .filter { CGFloat($0.lowerBound) / scale > 52 }
            let last = dots.last!
            let dotY = CGFloat(last.lowerBound + last.upperBound - 1) / (2 * scale)
            precondition(abs(dotY - dateY) <= 1, "\(stage): today's dot must center on today's date row")
        }
        print("\(stage): date/cell center=\(dateY)/\(cellY)")
        return dateY
    }

    static func bands(_ bitmap: NSBitmapImageRep, x: Int, matching: (NSColor) -> Bool) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start: Int?
        for y in 0...bitmap.pixelsHigh {
            let match = y < bitmap.pixelsHigh && matching(bitmap.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!)
            if match, start == nil { start = y }
            if !match, let lower = start { result.append(lower..<y); start = nil }
        }
        return result
    }

    static func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}
