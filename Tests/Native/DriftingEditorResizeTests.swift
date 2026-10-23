import AppKit
import SwiftUI
@testable import DayTimeline

@MainActor private final class Draft: ObservableObject {
    @Published var end = Date(timeIntervalSince1970: 1_800_003_600)
    @Published var configuration: ActualOffTask? = .init(mode: .partial, ranges: [.init(start: 2400, end: 3600)])
}

@MainActor @main enum DriftingEditorResizeTests {
    static func main() {
        _ = NSApplication.shared
        Task { @MainActor in
            let draft = Draft()
            let host = NSHostingView(rootView: Fixture(draft: draft))
            let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 400, height: 300),
                styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            window.orderFront(nil)
            try? await Task.sleep(for: .milliseconds(200))
            draft.end = Date(timeIntervalSince1970: 1_800_003_000)
            try? await Task.sleep(for: .milliseconds(200))
            guard draft.configuration?.ranges == [.init(start: 2400, end: 3000)] else {
                print("FAIL: shortening Actual must clip the editor's partial range so Save remains available")
                exit(1)
            }
            guard let slider = descendants(host).compactMap({ $0 as? NSSlider }).first else {
                print("FAIL: missing slider"); exit(1)
            }
            slider.doubleValue = slider.minValue + (slider.maxValue - slider.minValue) * 0.75
            slider.sendAction(slider.action, to: slider.target)
            try? await Task.sleep(for: .milliseconds(150))
            draft.end = Date(timeIntervalSince1970: 1_800_003_600)
            try? await Task.sleep(for: .milliseconds(200))
            guard draft.configuration?.ranges == [.init(start: 2400, end: 3600)] else {
                print("FAIL: adjusting both session endpoints must not lose the uncommitted annotation")
                exit(1)
            }
            guard draft.configuration?.intensity == 0.75 else {
                print("FAIL: restored range must retain the edited intensity"); exit(1)
            }
            // Disabling and restoring while clipped must keep the same source.
            draft.end = Date(timeIntervalSince1970: 1_800_003_000)
            try? await Task.sleep(for: .milliseconds(150))
            for fraction in [0.0, 0.5] {
                slider.doubleValue = slider.minValue + (slider.maxValue - slider.minValue) * fraction
                slider.sendAction(slider.action, to: slider.target)
                try? await Task.sleep(for: .milliseconds(150))
            }
            draft.end = Date(timeIntervalSince1970: 1_800_003_600)
            try? await Task.sleep(for: .milliseconds(150))
            guard draft.configuration?.ranges == [.init(start: 2400, end: 3600)], draft.configuration?.intensity == 0.5 else {
                print("FAIL: zero/restoration during resizing must not discard the protected tail"); exit(1)
            }
            window.orderOut(nil)
            print("PASS: shortening Actual clips the shared editor draft")
            exit(0)
        }
        NSApplication.shared.run()
    }
    static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
}

private struct Fixture: View {
    @ObservedObject var draft: Draft
    var body: some View {
        OffTaskEditor(configuration: $draft.configuration,
            startTime: Date(timeIntervalSince1970: 1_800_000_000), endTime: draft.end, color: .blue)
    }
}
