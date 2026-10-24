import AppKit
import SwiftData
import SwiftUI
import Vision
@testable import DayTimeline

@MainActor @main enum DayDeadlineFloatingTests {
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
        let store = CalendarStore(modelContext: container.mainContext)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let day = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: .now))!
        let defaults = UserDefaults(suiteName: "DayTimeline.DayDeadlineFloatingTests.\(UUID())")!
        defaults.set(AppBackgroundChoice.system.rawValue, forKey: CustomAppearancePreferences.backgroundChoiceKey)
        defaults.set(TimelineTemporalBackgroundChoice.seaBlueBeige.rawValue,
            forKey: CustomAppearancePreferences.temporalBackgroundChoiceKey)
        let interaction = TimelineSessionInteraction(store: store)
        var canvasTapCount = 0
        let view = DayTimelineView(store: store, displayedDate: .constant(day), viewMode: .constant(.day),
            calendar: calendar, onCreateEntry: { _ in canvasTapCount += 1 })
            .environment(interaction).modelContainer(container).defaultAppStorage(defaults)
        let empty = try await render(view, name: "empty")
        let deadline = DeadlineItem(id: UUID(), title: "Floating deadline", dueDate: day.addingTimeInterval(18 * 3600),
            category: store.deadlineCategories[0], note: "", isCompleted: false, createdAt: day)
        store.addDeadline(deadline)

        _ = try await render(view, name: "deadline", afterRender: { window, bitmap in
            // x14 is inside the temporal canvas, but outside the inset card.
            // An opaque header strip changes these pixels by far more than a shadow.
            let deltas = (45..<130).map { distance(pixel(bitmap, 14, $0), pixel(empty, 14, $0)) }
            precondition(deltas.max()! < 0.25,
                "DDL must float above the existing calendar, not extend the header background: max delta=\(deltas.max()!)")
            for y in 240..<420 {
                precondition(distance(pixel(bitmap, 700, y), pixel(empty, 700, y)) < 0.03,
                    "Adding a deadline must not move the calendar's hour grid")
            }
            let title = try textBounds("Floating deadline", in: bitmap)
            sendClick(window, at: CGPoint(x: title.midX * 840, y: title.midY * 560))
            for _ in 0..<16 { try await Task.sleep(for: .milliseconds(25)) }
            precondition(!window.sheets.isEmpty, "A floating DDL must still open its detail when clicked")
            precondition(canvasTapCount == 0, "Clicking a DDL must not create a time block underneath")
            for sheet in window.sheets { window.endSheet(sheet) }
        })

        _ = try await render(view, name: "deadline-complete", afterRender: { window, bitmap in
            let title = try textBounds("Floating deadline", in: bitmap)
            sendClick(window, at: CGPoint(x: 32, y: title.midY * 560))
            for _ in 0..<16 { try await Task.sleep(for: .milliseconds(25)) }
            precondition(store.deadline(id: deadline.id)?.isCompleted == true,
                "The floating DDL's checkbox must remain interactive")
            precondition(canvasTapCount == 0)
        })
        let completed = try await render(view, name: "completed")
        for y in 45..<130 {
            precondition(distance(pixel(completed, 14, y), pixel(empty, 14, y)) < 0.03,
                "Completing the final DDL must remove the overlay without leaving a reserved band")
        }

        store.toggleDeadlineCompletion(deadline)
        let category = store.categories[0]
        store.addScheduledEvent(ScheduledEvent(id: UUID(), title: "All day", category: category,
            startTime: day, endTime: calendar.date(byAdding: .day, value: 1, to: day)!, isAllDay: true))
        container.mainContext.insert(PersistedTinyTaskItem(title: "Important memo", targetDate: day,
            rangeStartDate: day, isHighImportance: true, sortOrder: 0))
        try container.mainContext.save()
        store.refreshFromPersistentStore()
        for index in 0..<3 {
            store.addDeadline(DeadlineItem(id: UUID(), title: "Extra task \(index)",
                dueDate: day.addingTimeInterval(Double(19 + index) * 3600),
                category: store.deadlineCategories[0], note: "", isCompleted: false, createdAt: day))
        }
        _ = try await render(view, name: "coexist", afterRender: { window, bitmap in
            let allDay = try textBounds("All day", in: bitmap)
            let ddl = try textBounds("Floating deadline", in: bitmap)
            precondition(!allDay.intersects(ddl), "DDL and all-day labels must not overlap")
            _ = try textBounds("Important memo", in: bitmap)
            precondition((try? textBounds("Extra task 2", in: bitmap)) == nil,
                "More than three deadlines should initially be collapsed")
            let lastRow = try textBounds("Extra task 1", in: bitmap)
            sendClick(window, at: CGPoint(x: 420, y: lastRow.minY * 560 - 13))
            for _ in 0..<20 { try await Task.sleep(for: .milliseconds(25)) }
            let host = window.contentView!
            host.layoutSubtreeIfNeeded()
            let expanded = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: expanded)
            _ = try textBounds("Extra task 2", in: expanded)
        })
        print("PASS: Day DDL floats over unchanged canvas; native details/checkbox/expansion work and all-day/memo coexist")
    }

    static func render<V: View>(_ view: V, name: String,
        afterRender: ((NSWindow, NSBitmapImageRep) async throws -> Void)? = nil) async throws -> NSBitmapImageRep {
        let root = view.environment(\.colorScheme, .dark).frame(width: 840, height: 560)
            .background(Color(hexRGB: "#3E6491")!)
            .transaction { $0.animation = nil; $0.disablesAnimations = true }
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 840, height: 560),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(25)) }
        if let scroll = descendants(host).compactMap({ $0 as? NSScrollView }).first {
            var stableSamples = 0
            for _ in 0..<80 {
                scroll.contentView.scroll(to: CGPoint(x: 0, y: 500))
                scroll.reflectScrolledClipView(scroll.contentView)
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(25))
                stableSamples = abs(scroll.contentView.bounds.minY - 500) < 0.01 ? stableSamples + 1 : 0
                if stableSamples >= 4 { break }
            }
            precondition(stableSamples >= 4)
        }
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if let directory = ProcessInfo.processInfo.environment["DAY_DDL_ARTIFACTS"] {
            try bitmap.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
        try await afterRender?(window, bitmap)
        return bitmap
    }

    static func textBounds(_ title: String, in bitmap: NSBitmapImageRep) throws -> CGRect {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.004
        try VNImageRequestHandler(cgImage: bitmap.cgImage!, options: [:]).perform([request])
        let result = request.results!.first {
            $0.topCandidates(1).first?.string.localizedCaseInsensitiveContains(title) == true
        }
        guard let result else { throw NSError(domain: "DayDeadlineFloating", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Missing visible label: \(title)"]) }
        return result.boundingBox
    }

    static func sendClick(_ window: NSWindow, at point: CGPoint) {
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
    }
    static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    static func pixel(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> NSColor {
        let scale = Double(bitmap.pixelsWide) / 840
        return bitmap.colorAt(x: Int(Double(x) * scale), y: Int(Double(y) * scale))!.usingColorSpace(.sRGB)!
    }
    static func distance(_ a: NSColor, _ b: NSColor) -> Double {
        abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
    }
}
