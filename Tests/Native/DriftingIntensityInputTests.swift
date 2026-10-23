import AppKit
import SwiftData
import SwiftUI
@testable import DayTimeline

@MainActor private final class Draft: ObservableObject {
    @Published var end = Date(timeIntervalSince1970: 1_800_003_600)
    @Published var configuration: ActualOffTask? = .init(mode: .partial,
        ranges: [.init(start: 600, end: 1200)], intensity: 0.5)
}

@MainActor @main enum DriftingIntensityInputTests {
    static func main() {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await verify(); print("PASS: mounted slider draft, zero restoration, Cancel and persisted Save"); exit(0) }
            catch { print("FAIL: \(error)"); exit(1) }
        }
        NSApplication.shared.run()
    }

    static func verify() async throws {
        let draft = Draft()
        let (window, host) = mount(EditorFixture(draft: draft))
        defer { window.orderOut(nil); window.contentView = nil }
        await settle()
        try await setSlider(0, in: host)
        try require(draft.configuration == nil, "Slider zero must disable Drifting")
        try await setSlider(50, in: host)
        try require(draft.configuration?.ranges == [.init(start: 600, end: 1200)],
            "Re-enabling must retain the disabled partial ranges")
        try require(draft.configuration?.intensity == 0.5, "Slider percentage must update degree")
        try await setSlider(0, in: host)
        draft.end = Date(timeIntervalSince1970: 1_800_000_900)
        await settle()
        try await setSlider(50, in: host)
        try require(draft.configuration?.ranges == [.init(start: 600, end: 900)],
            "Resizing while off must clip the retained draft before re-enabling")
        draft.end = Date(timeIntervalSince1970: 1_800_003_600)
        await settle()
        draft.configuration = .init(mode: .partial, ranges: [.init(start: 0, end: 600, intensity: 0.25),
            .init(start: 600, end: 1200, intensity: 0.75)])
        await settle()
        try await setSlider(100, in: host)
        try require(draft.configuration?.intensity == 1 && draft.configuration?.ranges.allSatisfy { $0.intensity == nil } == true,
            "Explicit slider input must set a common degree, not keep stale merge overrides")

        let container = try ModelContainer(for: Schema(versionedSchema: DayTimelineSchemaV1.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = CalendarStore(modelContext: container.mainContext)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = ActualSession(id: UUID(), title: "Private test", category: store.categories[0],
            startTime: start, endTime: start.addingTimeInterval(3600),
            offTask: .init(mode: .whole))
        try require(store.addActualSessions([session]), "Fixture must persist")
        let (detailWindow, detailHost) = mount(DetailFixture(store: store, id: session.id))
        defer { detailWindow.orderOut(nil); detailWindow.contentView = nil }
        await settle()
        try await setSlider(100, in: detailHost)
        try require(store.actualSession(id: session.id)?.offTask?.intensity == nil,
            "Dragging must not publish before Save")
        try await press("Cancel", in: detailHost)
        try require(store.actualSession(id: session.id)?.offTask?.intensity == nil, "Cancel must keep legacy value")
        let reset = try slider(in: detailHost)
        try require(abs((reset.doubleValue - reset.minValue) / (reset.maxValue - reset.minValue) - 2.0 / 7.0) < 0.001,
            "Cancel must also reset the visible slider")
        try await setSlider(100, in: detailHost)
        try await press("Save", in: detailHost)
        let reader = CalendarStore(modelContext: ModelContext(container))
        try require(reader.actualSession(id: session.id)?.offTask?.intensity == 1,
            "Save must retain the degree after a fresh context read")
        let interaction = TimelineSessionInteraction(store: store)
        let edit = NavigationStack { EditActualSessionView(store: store, session: reader.actualSession(id: session.id)!) }
            .modelContainer(container).environment(interaction).frame(width: 600, height: 600)
        let (editWindow, editHost) = mount(edit)
        await settle()
        try await setSlider(50, in: editHost)
        try require(store.actualSession(id: session.id)?.offTask?.intensity == 1,
            "Edit Actual must keep the degree as an unsaved draft")
        editWindow.orderOut(nil); editWindow.contentView = nil

        var didLog = false
        let logDraft = LogActualDraft(eventID: UUID(), title: "Planned private test", category: session.category,
            note: nil, locationName: nil, plannedOccurrenceStartTime: start,
            plannedOccurrenceEndTime: start.addingTimeInterval(3600), plannedTitleSnapshot: "Planned private test",
            plannedCategoryNameSnapshot: session.category.name, plannedLocationSnapshot: nil,
            plannedNoteSnapshot: nil, linkedItemSelection: nil, startTime: start,
            endTime: start.addingTimeInterval(3600))
        let log = LogActualDialogView(store: store, draft: logDraft, categories: store.categories,
            onCancel: {}, onLog: { _, _, _, _, _, _, _, _, _ in didLog = true })
            .modelContainer(container).environment(interaction).frame(height: 600)
        let (logWindow, logHost) = mount(log)
        defer { logWindow.orderOut(nil); logWindow.contentView = nil }
        await settle()
        try await setSlider(65, in: logHost)
        try require(!didLog, "Plan → Log Actual must not submit merely by adjusting the slider")
        print("PASS: shared slider mounted in Actual detail, Edit Actual and Plan → Log Actual")
    }

    static func mount<V: View>(_ view: V) -> (NSWindow, NSView) {
        let host = NSHostingView(rootView: view.padding(16).environment(\.colorScheme, .dark))
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 600, height: 400),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host; window.makeKeyAndOrderFront(nil)
        return (window, host)
    }
    static func slider(in host: NSView) throws -> NSSlider {
        guard let value = descendants(host).compactMap({ $0 as? NSSlider }).first(where: {
            !$0.isHiddenOrHasHiddenAncestor && $0.window != nil
        }) else { throw failure("The visible editor must contain an intensity slider") }
        return value
    }
    static func setSlider(_ value: Double, in host: NSView) async throws {
        let control = try slider(in: host)
        control.doubleValue = control.minValue + (control.maxValue - control.minValue) * value / 100
        try require(control.sendAction(control.action, to: control.target), "Slider must deliver its change")
        await settle()
    }
    static func press(_ title: String, in host: NSView) async throws {
        // Fixed fixture: the right-aligned action row is 20pt above the
        // bottom. SwiftUI draws these buttons without NSButton/AX children.
        let local = CGPoint(x: host.bounds.width - (title == "Save" ? 45 : 110), y: host.bounds.height - 20)
        let point = host.convert(local, to: nil)
        guard let window = host.window,
              let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1),
              let up = NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime + 0.01, windowNumber: window.windowNumber,
                context: nil, eventNumber: 2, clickCount: 1, pressure: 0) else { throw failure("Missing test window") }
        NSApplication.shared.postEvent(up, atStart: true)
        window.sendEvent(down)
        await settle()
    }
    static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    static func settle() async { try? await Task.sleep(for: .milliseconds(150)) }
    static func require(_ condition: Bool, _ message: String) throws { if !condition { throw failure(message) } }
    static func failure(_ message: String) -> NSError { NSError(domain: "DriftingInput", code: 1,
        userInfo: [NSLocalizedDescriptionKey: message]) }
}

private struct EditorFixture: View {
    @ObservedObject var draft: Draft
    var body: some View { OffTaskEditor(configuration: $draft.configuration,
        startTime: Date(timeIntervalSince1970: 1_800_000_000),
        endTime: draft.end, color: .orange) }
}
private struct DetailFixture: View {
    let store: CalendarStore
    let id: UUID
    var body: some View {
        if let session = store.actualSession(id: id) { ActualOffTaskDetailEditor(store: store, session: session) }
    }
}
