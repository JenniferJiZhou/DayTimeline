import AppKit
import SwiftUI
@testable import DayTimeline

@MainActor private final class Draft: ObservableObject {
    static let mixed = ActualOffTask(mode: .partial, ranges: [
        .init(start: 0, end: 600, intensity: 0.25), .init(start: 600, end: 1200, intensity: 0.75)])
    @Published var value: ActualOffTask? = mixed
}

@MainActor @main enum DriftingMixedCoverageTests {
    static func main() {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.accessory)
        Task { @MainActor in
            let draft = Draft()
            let host = NSHostingView(rootView: Fixture(draft: draft).padding(16))
            let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 600, height: 400),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = host; window.makeKeyAndOrderFront(nil)
            await settle()
            var failures: [String] = []
            if let picker = descendants(host).compactMap({ $0 as? NSSegmentedControl }).first {
                picker.selectedSegment = 0; picker.sendAction(picker.action, to: picker.target)
                await settle()
                if draft.value?.resolvedIntensity != 0.75 { failures.append("Whole must retain the displayed 75%") }
                picker.selectedSegment = 1; picker.sendAction(picker.action, to: picker.target)
                await settle()
                if draft.value?.ranges != Draft.mixed.ranges { failures.append("Returning to Part must retain the mixed original ranges") }
            } else { failures.append("Missing visible coverage control") }
            window.orderOut(nil); window.contentView = nil
            for failure in failures { print("FAIL: \(failure)") }
            if failures.isEmpty { print("PASS: mixed coverage switch retains displayed degree without overwriting existing bands") }
            exit(failures.isEmpty ? 0 : 1)
        }
        NSApplication.shared.run()
    }
    static func settle() async { try? await Task.sleep(for: .milliseconds(180)) }
    static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
}

private struct Fixture: View {
    @ObservedObject var draft: Draft
    var body: some View { OffTaskEditor(configuration: $draft.value,
        startTime: Date(timeIntervalSince1970: 1_800_000_000),
        endTime: Date(timeIntervalSince1970: 1_800_003_600), color: .orange) }
}
