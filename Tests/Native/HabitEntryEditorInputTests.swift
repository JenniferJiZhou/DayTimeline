import AppKit
import CoreText
import SwiftData
import SwiftUI
@testable import DayTimeline

/// Exercises the real editor presentation with a private in-memory store.
/// Clicking the note field must show a caret and allow selection as well as
/// typing. Save and Cancel must still respect the draft boundary.
@main enum HabitEntryEditorInputTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await runTest()
                exit(0)
            } catch {
                print("FAIL: \(error.localizedDescription)")
                exit(1)
            }
        }
        NSApplication.shared.run()
    }

    @MainActor static func runTest() async throws {
        // The command-line test bundle has no app resources. Register the
        // real app fonts for this process so the caret check covers Neucha.
        for name in ["Neucha", "LongCang-Regular"] {
            let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/Fonts/\(name).ttf")
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let container = try ModelContainer(for: PersistedHabit.self, PersistedHabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = HabitStore(modelContainer: container)
        store.load(window: HabitDatePolicy.initialWindow(today: store.today))
        let habit = try store.createHabit(title: "Read")
        try store.checkIn(habitID: habit.id, day: store.today)
        let presentation = EditorFixturePresentation()
        let host = NSHostingView(rootView: EditorFixture(store: store, habit: habit, presentation: presentation)
            .environment(\.colorScheme, .dark)
            .environment(\.font, AppTypography.text(.body)))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 500, height: 420),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Isolated Tracker editor test"
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        await settle()
        presentation.isPresented = true
        await settle()

        guard let editorWindow = NSApplication.shared.windows.first(where: {
            $0 !== window && $0.isVisible && String(describing: type(of: $0)).contains("Popover")
        }), let idleContent = editorWindow.contentView else {
            throw failure("The note editor popover must be visible")
        }
        guard !descendants(idleContent).contains(where: { $0 is NSTextView }) else {
            throw failure("An untouched empty note must show its placeholder until explicitly clicked")
        }
        try capture(editorWindow, name: "idle-note-placeholder")
        // This is inside the empty note rectangle above the action row.
        click(in: editorWindow, at: CGPoint(x: 50, y: 110))
        await settle()
        let (activeWindow, textView) = try noteEditor()
        guard activeWindow === editorWindow, editorWindow.firstResponder === textView,
              textView.string.isEmpty else {
            throw failure("Clicking the note field must focus its text input and keep the editor open")
        }
        guard textView.font?.fontName == "Neucha" else {
            throw failure("The cursor check must use the app's actual handwriting font")
        }
        print("Caret: font=Neucha, keyWindow=\(editorWindow.isKeyWindow), draws=\(textView.shouldDrawInsertionPoint)")
        guard editorWindow.isKeyWindow, textView.shouldDrawInsertionPoint else {
            throw failure("The focused note field must draw its insertion caret")
        }
        try capture(editorWindow, name: "empty-with-caret")

        let expected = "读了十页书\nRead 10 pages"
        textView.insertText(expected, replacementRange: NSRange(location: 0, length: textView.string.utf16.count))
        await settle()
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        guard textView.selectedRange() == NSRange(location: 2, length: 0),
              textView.shouldDrawInsertionPoint else {
            throw failure("The note caret must remain active when moving within entered text")
        }
        try capture(editorWindow, name: "text-with-caret")
        // Changing completion is a draft too; only Save may publish it.
        try chooseCompletion(segment: 1, in: editorWindow)
        guard store.completedEntry(habitID: habit.id, day: store.today) != nil else {
            throw failure("Changing status must not save before Save is pressed")
        }
        try press("Save", in: editorWindow)
        await settle()
        let key = HabitCellKey(habitID: habit.id, day: store.today)
        guard let saved = store.recordedEntry(habitID: habit.id, day: store.today),
              !saved.isCompleted, saved.isIncomplete, saved.note == expected,
              HabitCellAccessibility.value(for: saved, isFuture: false) == "Not completed, with note" else {
            throw failure("Save must persist an incomplete record and its note")
        }

        presentation.isPresented = true
        await settle()
        guard let reopenedPopover = NSApplication.shared.windows.first(where: {
            $0 !== window && $0.isVisible && String(describing: type(of: $0)).contains("Popover")
        }) else { throw failure("The saved note must reopen") }
        click(in: reopenedPopover, at: CGPoint(x: 50, y: 110))
        await settle()
        let (reopenedWindow, reopenedText) = try noteEditor()
        guard reopenedText.string == expected else { throw failure("Reopening must show the saved note") }
        try chooseCompletion(segment: 0, in: reopenedWindow)
        reopenedText.insertText("Discard this draft", replacementRange:
            NSRange(location: 0, length: reopenedText.string.utf16.count))
        await settle()
        try press("Cancel", in: reopenedWindow)
        await settle()
        guard store.cells[key]?.note == expected, store.cells[key]?.isCompleted == false else {
            throw failure("Cancel must leave the saved note and incomplete status unchanged")
        }
        print("PASS: empty-note caret, multiline input, incomplete Save, reopen and status/note Cancel")
    }

    @MainActor static func chooseCompletion(segment: Int, in window: NSWindow) throws {
        guard let content = window.contentView,
              let picker = descendants(content).compactMap({ $0 as? NSSegmentedControl }).first,
              picker.segmentCount == 2 else {
            throw failure("The editor must let the user choose completed or not completed")
        }
        picker.selectedSegment = segment
        guard picker.sendAction(picker.action, to: picker.target) else {
            throw failure("The completion choice must update the editor draft")
        }
    }

    @MainActor static func noteEditor() throws -> (NSWindow, NSTextView) {
        for window in NSApplication.shared.windows where window.isVisible {
            guard let content = window.contentView else { continue }
            if let text = descendants(content).compactMap({ $0 as? NSTextView }).first {
                return (window, text)
            }
        }
        throw failure("The presented editor must contain a note field")
    }

    @MainActor static func press(_ title: String, in window: NSWindow) throws {
        let isSave = title == "Save"
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: isSave ? "\r" : "\u{1b}",
            charactersIgnoringModifiers: isSave ? "\r" : "\u{1b}",
            isARepeat: false, keyCode: isSave ? 36 : 53)!
        guard window.performKeyEquivalent(with: event) else { throw failure("Inactive \(title) shortcut") }
    }

    @MainActor static func click(in window: NSWindow, at point: CGPoint) {
        // SwiftUI's mouse tracking consumes the queued up event synchronously.
        for type in [NSEvent.EventType.leftMouseUp, .leftMouseDown] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            if type == .leftMouseUp { NSApplication.shared.postEvent(event, atStart: false) }
            else { window.sendEvent(event) }
        }
    }

    @MainActor static func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }

    @MainActor static func capture(_ window: NSWindow, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HABIT_EDITOR_ARTIFACTS"],
              let content = window.contentView,
              let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)
        else { return }
        content.cacheDisplay(in: content.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to:
            URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
    }

    @MainActor static func settle() async {
        for _ in 0..<10 { try? await Task.sleep(for: .milliseconds(20)) }
    }

    static func failure(_ message: String) -> NSError {
        NSError(domain: "HabitEntryEditorInputTests", code: 1,
            userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private final class EditorFixturePresentation: ObservableObject {
    @Published var isPresented = false
}

private struct EditorFixture: View {
    let store: HabitStore
    let habit: HabitSnapshot
    @ObservedObject var presentation: EditorFixturePresentation

    var body: some View {
        Button("Edit") { presentation.isPresented = true }
            .habitEntryEditor(isPresented: $presentation.isPresented) {
                if let entry = store.recordedEntry(habitID: habit.id, day: store.today) {
                    HabitEntryEditor(store: store, habit: habit, entry: entry)
                }
            }
            .frame(width: 500, height: 420)
    }
}
