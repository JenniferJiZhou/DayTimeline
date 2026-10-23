import AppKit
import SwiftUI
@testable import DayTimeline

@MainActor @main enum DriftingSurfaceTests {
    static func main() {
        _ = NSApplication.shared
        Task { @MainActor in
            do { try await verify(); exit(0) }
            catch { print("FAIL: \(error)"); exit(1) }
        }
        NSApplication.shared.run()
    }

    static func verify() async throws {
        let plain = try await render([])
        let partial = try await render([.init(start: 0.25, end: 0.75)])
        let whole = try await render([.init(start: 0, end: 1)])
        let low = try await render([.init(start: 0, end: 1, intensity: 0.1)])
        let high = try await render([.init(start: 0, end: 1, intensity: 1)])
        // At y=19: x=2 and x=6 share a 17pt tile, but occupy
        // neighboring 4.4pt tiles. This fails a fixed-size renderer.
        precondition(distance(pixel(high, 2, 19), pixel(high, 6, 19)) < 0.01)
        precondition(distance(pixel(low, 2, 19), pixel(low, 6, 19)) > 0.07)
        let mixed = try await render([.init(start: 0, end: 0.5, intensity: 0.1),
            .init(start: 0.5, end: 1, intensity: 1)])
        precondition(distance(pixel(mixed, 2, 19), pixel(low, 2, 19)) < 0.01)
        precondition(distance(pixel(mixed, 10, 87), pixel(high, 10, 87)) < 0.01)
        // Samples lie at the centers of adjacent 7pt cells, away from corners.
        precondition(distance(pixel(partial, 17.5, 45.5), pixel(partial, 24.5, 45.5)) > 0.07,
            "annotated time must show alternating lighter and original-color squares")
        for y in [10.5, 108.5] {
            precondition(distance(pixel(partial, 17.5, y), pixel(plain, 17.5, y)) < 0.01,
                "non-annotated time must keep its original appearance")
            precondition(distance(pixel(whole, 17.5, y), pixel(whole, 24.5, y)) > 0.07,
                "whole-session mode must texture the entire block")
        }
        print("PASS: fine checkerboard appears only within partial bands, or across the whole session")
    }

    static func render(_ bands: [OffTaskBand]) async throws -> NSBitmapImageRep {
        let root = SessionBlockSurface(categoryColor: .blue, categoryRGB: RGBColor(hex: "#0000FF"),
            state: .actual, style: .clean, background: .navyBlue,
            stableIdentifier: "drifting-test", height: 120, cornerRadius: 8, offTaskBands: bands)
            .frame(width: 100, height: 120).background(.black)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 100, height: 120),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        for _ in 0..<10 { try await Task.sleep(for: .milliseconds(20)) }
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if let path = ProcessInfo.processInfo.environment["DRIFTING_ARTIFACTS"] {
            let name = bands.isEmpty ? "plain" : bands.count > 1 ? "mixed" :
                bands[0].intensity != ActualOffTask.legacyIntensity ? "degree-\(bands[0].intensity)" :
                bands[0].start == 0 ? "whole" : "partial"
            try bitmap.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: path).appendingPathComponent("\(name).png"))
        }
        return bitmap
    }

    static func pixel(_ bitmap: NSBitmapImageRep, _ x: Double, _ y: Double) -> NSColor {
        let scale = Double(bitmap.pixelsWide) / 100
        return bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))!.usingColorSpace(.sRGB)!
    }

    static func distance(_ a: NSColor, _ b: NSColor) -> Double {
        abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
    }
}
