import AppKit
import CoreText
import SwiftUI
@testable import DayTimeline

@MainActor @main enum DriftingHeaderLayoutTests {
    static func main() {
        _ = NSApplication.shared
        let fontURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/Fonts/Neucha.ttf")
        CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil)
        Task { @MainActor in
            do {
                for width in [600.0, 340.0] { try await verify(width: width) }
                print("PASS: Drifting slider has its own usable row at wide and narrow widths")
                exit(0)
            } catch { print("FAIL: \(error)"); exit(1) }
        }
        NSApplication.shared.run()
    }

    static func verify(width: Double) async throws {
        let host = NSHostingView(rootView: Fixture().padding(16)
            .environment(\.font, AppTypography.text(.body)))
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: width, height: 180),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        for _ in 0..<10 { try await Task.sleep(for: .milliseconds(20)) }
        host.layoutSubtreeIfNeeded()
        let controls = descendants(host).filter { !$0.isHiddenOrHasHiddenAncestor && $0.window != nil }
        guard let slider = controls.first(where: { $0 is NSSlider }),
              let picker = controls.first(where: { $0 is NSSegmentedControl || $0 is NSPopUpButton }) else {
            throw NSError(domain: "DriftingLayout", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The slider and coverage control must be visible"])
        }
        let sliderRect = slider.convert(slider.bounds, to: host)
        let pickerRect = picker.convert(picker.bounds, to: host)
        guard abs(sliderRect.midY - pickerRect.midY) >= 20, sliderRect.width >= 200,
              sliderRect.minX >= 0, sliderRect.maxX <= host.bounds.maxX,
              pickerRect.maxX <= host.bounds.maxX,
              !controls.contains(where: { $0 is NSSwitch }) else {
            throw NSError(domain: "DriftingLayout", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "\(width)pt: slider must have an independent, unclipped row; slider=\(sliderRect), picker=\(pickerRect)"])
        }
    }

    static func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}

private struct Fixture: View {
    @State private var configuration: ActualOffTask? = .init(mode: .whole)
    var body: some View {
        OffTaskEditor(configuration: $configuration,
            startTime: Date(timeIntervalSince1970: 1_800_000_000),
            endTime: Date(timeIntervalSince1970: 1_800_003_600), color: .blue)
    }
}
