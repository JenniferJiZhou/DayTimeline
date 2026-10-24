import AppKit
import SwiftData
import SwiftUI
import Vision
@testable import DayTimeline

/// Exercises the real Day/Week renderers, not just the date formatter.
/// All calendar records live in an isolated in-memory container.
@MainActor @main enum SessionTimeRangeRenderingTests {
    static func main() {
        setbuf(stdout, nil)
        _ = NSApplication.shared
        Task { @MainActor in
            do { try await verify(); exit(0) }
            catch { print("FAIL: \(error)"); exit(1) }
        }
        NSApplication.shared.run()
    }

    static func verify() async throws {
        let container = try ModelContainer(for: Schema(versionedSchema: DayTimelineSchemaV1.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let day = calendar.date(from: DateComponents(year: 2026, month: 10, day: 20))!
        let category = LifeCategory(id: UUID(), name: "Rest", symbolName: "moon", colorName: "custom:#17385C", sortOrder: 0)
        container.mainContext.insert(PersistedLifeCategory(id: category.id, name: category.name,
            symbolName: category.symbolName, colorName: category.colorName, sortOrder: 0))
        try container.mainContext.save()
        let store = CalendarStore(modelContext: container.mainContext)
        let start = day.addingTimeInterval(-20 * 60)
        let end = day.addingTimeInterval((8 * 60 + 20) * 60)
        precondition(store.addActualSession(ActualSession(id: UUID(), title: "Sleep", category: category,
            startTime: start, endTime: end)))
        let interaction = TimelineSessionInteraction(store: store)
        let dayView = DayTimelineView(store: store, displayedDate: .constant(day),
            viewMode: .constant(.day), calendar: calendar, onCreateEntry: { _ in })
            .environment(interaction).modelContainer(container)
        let weekView = WeekTimelineView(store: store, anchorDate: .constant(day),
            viewMode: .constant(.week), calendar: calendar)
            .environment(interaction).modelContainer(container)
        for (name, view) in [("day", AnyView(dayView)), ("week", AnyView(weekView))] {
            let text = try await renderAndRead(view, name: name, calendar: calendar)
            precondition(text.contains("23:40") && text.contains("8:20"),
                "\(name) must display the original overnight interval, not a midnight-clipped range: \(text)")
        }

        store.addScheduledEvent(ScheduledEvent(id: UUID(), title: "Trip", category: category,
            startTime: day.addingTimeInterval(-2 * 86400 + 23 * 3600 + 40 * 60),
            endTime: end))
        let text = try await renderAndRead(AnyView(weekView), name: "week-multi-day", calendar: calendar)
        let compactText = text.lowercased().replacingOccurrences(of: " ", with: "")
        precondition(compactText.contains("18oct23:40") && compactText.contains("20oct8:20"),
            "A two-day span must show the original dates in the actual Week renderer: \(text)")
        print("PASS: Day and Week show full overnight times; multi-day Week blocks show dates")
    }

    static func renderAndRead(_ view: AnyView, name: String, calendar: Calendar) async throws -> String {
        let root = view.environment(\.calendar, calendar).environment(\.locale, Locale(identifier: "en_GB"))
            .environment(\.colorScheme, .light).frame(width: 1400, height: 850).background(.white)
            .transaction { $0.animation = nil; $0.disablesAnimations = true }
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 1400, height: 850),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(25)) }
        // Hold the viewport at midnight through SwiftUI's initial scroll reconciliation.
        for _ in 0..<20 {
            for scroll in descendants(host).compactMap({ $0 as? NSScrollView }) where scroll.documentView!.bounds.height > scroll.bounds.height {
                scroll.contentView.scroll(to: CGPoint(x: scroll.contentView.bounds.minX, y: 0))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(25))
        }
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if let directory = ProcessInfo.processInfo.environment["SESSION_TIME_ARTIFACTS"] {
            try bitmap.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
        let image = bitmap.cgImage!
        // Vision downsamples large full-window captures. Overlapping tiles keep
        // small time glyphs legible without changing production font sizes.
        var images = [image]
        for x in [0, image.width / 2 - 40] {
            for y in [0, image.height / 2 - 40] {
                let rect = CGRect(x: x, y: y, width: image.width / 2 + 40, height: image.height / 2 + 40)
                    .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
                images.append(image.cropping(to: rect)!)
            }
        }
        var fragments: [String] = []
        for image in images {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.minimumTextHeight = 0.004
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            fragments += request.results!.compactMap { $0.topCandidates(1).first?.string }
        }
        let text = fragments.joined(separator: " ")
        print("\(name): \(text)")
        return text
    }

    static func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}
