import AppKit
import SwiftData
import SwiftUI
@testable import DayTimeline

/// Renders the actual Day/Week surfaces with a private in-memory store.
/// Launch arguments set appearance for this process only, never production defaults.
@MainActor @main enum AllDayCalendarRenderingTests {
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
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 16))!
        let category = LifeCategory(id: UUID(), name: "Holiday", symbolName: "house",
                                   colorName: "custom:#FFE28D", sortOrder: 0)
        container.mainContext.insert(PersistedLifeCategory(id: category.id, name: category.name,
            symbolName: category.symbolName, colorName: category.colorName, sortOrder: 0))
        try container.mainContext.save()
        store.refreshFromPersistentStore()
        let interaction = TimelineSessionInteraction(store: store)
        var canvasTapCount = 0
        let dayView = DayTimelineView(store: store, displayedDate: .constant(start),
            viewMode: .constant(.day), calendar: calendar, onCreateEntry: { _ in canvasTapCount += 1 })
            .environment(interaction).modelContainer(container)
        let emptyDay = try await render(dayView, name: "day-without-all-day")
        for index in 0..<3 {
            let day = calendar.date(byAdding: .day, value: index, to: start)!
            store.addScheduledEvent(ScheduledEvent(id: UUID(), title: "Reading Week", category: category,
                startTime: day, endTime: calendar.date(byAdding: .day, value: 1, to: day)!, isAllDay: true))
        }
        let day = try await render(dayView, name: "day", afterRender: { window, bitmap in
            for y in 200..<440 {
                precondition(distance(pixel(bitmap, 600, y), pixel(emptyDay, 600, y)) < 0.02,
                    "All-day labels must float above the canvas without shifting the hour grid")
            }
            let ys = (0..<200).filter { isYellow(pixel(bitmap, 400, $0)) }
            precondition(!ys.isEmpty)
            let y = ys[ys.count / 2]
            precondition(distance(pixel(bitmap, 14, y), pixel(emptyDay, 14, y)) < 0.02,
                "The gap next to an all-day label must reveal the same calendar background as an empty day")
            try await tap(window, at: CGPoint(x: 400, y: 560 - CGFloat(y)))
            precondition(canvasTapCount == 0, "Tapping an all-day label must not create a time block underneath")
            sendClick(window, at: CGPoint(x: 400, y: 400))
            for _ in 0..<10 { try await Task.sleep(for: .milliseconds(25)) }
            precondition(canvasTapCount == 1, "Clear calendar space below the floating label must remain interactive")
        })
        let yellowY = (0..<200).filter { isYellow(pixel(day, 400, $0)) }
        precondition(!yellowY.isEmpty, "The actual Day view must show the all-day label")
        let centerY = yellowY[yellowY.count / 2]
        // The former shared card started at x16, surrounding an inset label.
        let edge = pixel(day, 18, centerY)
        let outside = pixel(day, 8, centerY)
        precondition(distance(edge, outside) < 0.03 || isYellow(edge),
            "All-day labels must not have a separate pale card around them")

        let weekView = WeekTimelineView(store: store, anchorDate: .constant(start),
            viewMode: .constant(.week), calendar: calendar)
            .environment(interaction).modelContainer(container)
        let week = try await render(weekView, name: "week")
        let yellowWeekY = (0..<240).filter { isYellow(pixel(week, 40, $0)) }
        precondition(!yellowWeekY.isEmpty, "The actual Week view must show the all-day band")
        // Sample below the title's glyphs, not through white text at a boundary.
        let bandY = yellowWeekY.last! - 2
        for x in [118, 119, 120, 121, 122, 238, 239, 240, 241, 242] {
            precondition(isYellow(pixel(week, x, bandY)),
                "A joined all-day band must have no rounded gap or divider at internal day boundaries")
        }
        precondition(!isYellow(pixel(week, 400, bandY)), "The band must stop after its final date")

        // Elevate the joined band with a memo on only Wednesday; add a Tuesday
        // deadline so its floating card also coexists with the shared band.
        let wednesday = calendar.date(byAdding: .day, value: 2, to: start)!
        container.mainContext.insert(PersistedTinyTaskItem(title: "Important memo", targetDate: wednesday, rangeStartDate: wednesday,
                                                          isHighImportance: true, sortOrder: 0))
        try container.mainContext.save()
        store.refreshFromPersistentStore()
        store.addDeadline(DeadlineItem(id: UUID(), title: "Assignment", dueDate: calendar.date(byAdding: .day, value: 1, to: start)!,
            category: store.deadlineCategories[0], note: "", isCompleted: false, createdAt: start))
        _ = try await render(weekView, name: "week-memo", afterRender: { window, bitmap in
            let ys = (0..<240).filter { isYellow(pixel(bitmap, 40, $0)) }
            precondition(!ys.isEmpty)
            let y = ys.last! - 2
            precondition(y > bandY + 15, "Memo rows must elevate the whole band, not only one day's fragment")
            for x in [118, 120, 122, 238, 240, 242] {
                precondition(isYellow(pixel(bitmap, x, y)), "Raised bands must remain connected across columns")
            }
            try await tap(window, at: CGPoint(x: 300, y: 560 - CGFloat(ys[ys.count / 2])))
        })

        container.mainContext.insert(PersistedTinyTaskItem(title: "Monday memo", targetDate: start,
            rangeStartDate: start, isHighImportance: true, sortOrder: 1))
        try container.mainContext.save()
        store.refreshFromPersistentStore()
        store.addDeadline(DeadlineItem(id: UUID(), title: "Monday assignment", dueDate: start.addingTimeInterval(18 * 3600),
            category: store.deadlineCategories[0], note: "", isCompleted: false, createdAt: start))
        let metadataDay = try await render(dayView, name: "day-memo-ddl")
        let mondayAllDay = store.scheduledEvents.first { $0.isAllDay && $0.startTime == start }!
        store.deleteScheduledEvent(id: mondayAllDay.id)
        let metadataWithoutAllDay = try await render(dayView, name: "day-memo-ddl-without-all-day")
        let metadataLabelYs = (0..<240).filter { isYellow(pixel(metadataDay, 400, $0)) }
        precondition(!metadataLabelYs.isEmpty)
        // DDL now floats below the all-day labels instead of occupying the
        // header. Without all-day content its shadow reaches into that gap;
        // compare the date/memo header above the shadow, not the floating band.
        for y in 0..<max(0, metadataLabelYs.first! - 20) {
            precondition(distance(pixel(metadataDay, 600, y), pixel(metadataWithoutAllDay, 600, y)) < 0.02,
                "All-day labels must not move or restyle the date and memo header")
        }
        for y in 260..<440 {
            precondition(distance(pixel(metadataDay, 600, y), pixel(metadataWithoutAllDay, 600, y)) < 0.02,
                "Memo/DDL coexistence must not make an all-day label reserve calendar height")
        }
        print("PASS: Day all-day labels overlay an unshifted calendar and receive native taps; Week joins across boundaries and clears memos/DDL")
    }

    static func tap(_ window: NSWindow, at point: CGPoint) async throws {
        sendClick(window, at: point)
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(25)) }
        precondition(!window.sheets.isEmpty, "A native tap on a floating all-day band must open its detail")
        for sheet in window.sheets { window.endSheet(sheet) }
    }

    static func sendClick(_ window: NSWindow, at point: CGPoint) {
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            window.sendEvent(event)
        }
    }

    static func render<V: View>(_ view: V, name: String,
        afterRender: ((NSWindow, NSBitmapImageRep) async throws -> Void)? = nil) async throws -> NSBitmapImageRep {
        let root = view.environment(\.colorScheme, .dark)
            .frame(width: 840, height: 560).background(Color(hexRGB: "#3E6491")!)
            .transaction { $0.animation = nil; $0.disablesAnimations = true }
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 840, height: 560),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(25)) }
        host.layoutSubtreeIfNeeded()
        if name.hasPrefix("day"), let scroll = descendants(host).compactMap({ $0 as? NSScrollView }).first {
            // Day's onAppear animates its initial scroll asynchronously. Compare
            // a controlled content offset, not two independently timed animations.
            // SwiftUI can reconcile its initial scroll/insets after a direct
            // native scroll. Observe a stable offset, not a fixed delay.
            var stableSamples = 0
            for _ in 0..<80 {
                scroll.contentView.scroll(to: CGPoint(x: 0, y: 500))
                scroll.reflectScrolledClipView(scroll.contentView)
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(25))
                stableSamples = abs(scroll.contentView.bounds.origin.y - 500) < 0.01 ? stableSamples + 1 : 0
                if stableSamples >= 4 { break }
            }
            precondition(stableSamples >= 4, "The screenshot fixture must hold its controlled scroll position")
            print("\(name): controlled scroll offset=\(scroll.contentView.bounds.origin.y), contentInsets=\(scroll.contentInsets)")
        }
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if let directory = ProcessInfo.processInfo.environment["ALL_DAY_ARTIFACTS"] {
            try bitmap.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
        try await afterRender?(window, bitmap)
        return bitmap
    }

    static func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }

    static func pixel(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> NSColor {
        let scale = Double(bitmap.pixelsWide) / 840
        return bitmap.colorAt(x: Int(Double(x) * scale), y: Int(Double(y) * scale))!.usingColorSpace(.sRGB)!
    }
    static func isYellow(_ color: NSColor) -> Bool {
        color.redComponent > 0.9 && color.greenComponent > 0.7 && color.blueComponent < 0.7
    }
    static func distance(_ a: NSColor, _ b: NSColor) -> Double {
        abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
    }
}
