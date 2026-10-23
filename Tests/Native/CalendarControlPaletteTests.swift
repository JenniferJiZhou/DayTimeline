import AppKit
import SwiftUI
@testable import DayTimeline

@MainActor @main enum CalendarControlPaletteTests {
    static func main() {
        _ = NSApplication.shared
        Task { @MainActor in
            do {
                for scheme in [ColorScheme.light, .dark] {
                    for canvas in [false, true] { try await verify(scheme: scheme, canvas: canvas) }
                }
                try await verifySelectionMark()
                print("PASS: themed controls render selected fills and paired labels on light/dark canvas and sheets")
                exit(0)
            } catch { print("FAIL: \(error)"); exit(1) }
        }
        NSApplication.shared.run()
    }

    static func verifySelectionMark() async throws {
        let defaults = UserDefaults(suiteName: "DayTimeline.SelectionPaletteTests.\(UUID())")!
        defaults.set(AppBackgroundChoice.system.rawValue, forKey: CustomAppearancePreferences.backgroundChoiceKey)
        defaults.set(TimelineTemporalBackgroundChoice.darkGreenMossGreen.rawValue,
            forKey: CustomAppearancePreferences.temporalBackgroundChoiceKey)
        let category = LifeCategory(id: UUID(), name: "Private", symbolName: "book", colorName: "blue", sortOrder: 0)
        let event = ScheduledEvent(id: UUID(), title: "Private", category: category,
            startTime: .now, endTime: .now.addingTimeInterval(3600))
        let actualID = UUID()
        let selection = ActualCalendarSelection(plan: ScheduledPlanLink(event: event), ids: [actualID])
        let root = ActualSelectionMark(selection: selection, actualID: actualID)
            .frame(width: 120, height: 80).frame(width: 200, height: 100, alignment: .topLeading)
            .background(.black).calendarControlTint(onCalendarSurface: true)
            .overlay(alignment: .bottomTrailing) {
                Rectangle().fill(Color(red: 131.0 / 255, green: 153.0 / 255, blue: 88.0 / 255)).frame(width: 20, height: 20)
            }
            .defaultAppStorage(defaults).environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 200, height: 100),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host; window.orderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        try await Task.sleep(for: .milliseconds(150))
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let scale = Double(bitmap.pixelsWide) / 200
        let border = bitmap.colorAt(x: Int(scale), y: Int(40 * scale))!.usingColorSpace(.sRGB)!
        let reference = bitmap.colorAt(x: Int(190 * scale), y: Int(90 * scale))!.usingColorSpace(.sRGB)!
        let delta = abs(border.redComponent - reference.redComponent) + abs(border.greenComponent - reference.greenComponent)
            + abs(border.blueComponent - reference.blueComponent)
        guard delta < 0.03 else { throw NSError(domain: "SelectionPalette", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Selected Actual border must use the active pair, not fixed blue"] ) }
    }

    static func verify(scheme: ColorScheme, canvas: Bool) async throws {
        let defaults = UserDefaults(suiteName: "DayTimeline.ControlPaletteTests.\(UUID())")!
        defaults.set(AppBackgroundChoice.system.rawValue, forKey: CustomAppearancePreferences.backgroundChoiceKey)
        defaults.set(TimelineTemporalBackgroundChoice.seaBlueBeige.rawValue,
            forKey: CustomAppearancePreferences.temporalBackgroundChoiceKey)
        let root = Fixture(scheme: scheme, canvas: canvas)
            .defaultAppStorage(defaults).environment(\.colorScheme, scheme)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 360, height: 180),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = host; window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        try await Task.sleep(for: .milliseconds(180))
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        // Hand-derived expected pair, not the policy under test.
        let scale = Double(bitmap.pixelsWide) / 360
        func sample(_ x: Int, _ y: Int) -> DayTimeline.RGBColor {
            let c = bitmap.colorAt(x: Int(Double(x) * scale), y: Int(Double(y) * scale))!.usingColorSpace(.sRGB)!
            return DayTimeline.RGBColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent)
        }
        // Compare with independently specified reference swatches in the
        // same bitmap: cacheDisplay uses the connected display's ICC profile.
        let blue = sample(330, 170), beige = sample(350, 170)
        let expected = scheme == .dark ? beige : blue
        let label = scheme == .dark ? blue : beige
        var fillPixels = 0, labelPixels = 0
        for y in 16..<48 {
            for x in 16..<90 {
                let pixel = sample(x, y)
                if pixel.squaredDistance(to: expected) < 0.005 { fillPixels += 1 }
                if pixel.squaredDistance(to: label) < 0.005 { labelPixels += 1 }
            }
        }
        if let directory = ProcessInfo.processInfo.environment["DRIFTING_ARTIFACTS"] {
            try bitmap.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: directory).appendingPathComponent("controls-\(scheme)-\(canvas).png"))
        }
        guard fillPixels > 500, labelPixels > 10 else {
            throw NSError(domain: "ControlPalette", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "\(scheme), canvas=\(canvas): expected paired fill/label; found \(fillPixels)/\(labelPixels)"])
        }
    }
}

private struct Fixture: View {
    let scheme: ColorScheme
    let canvas: Bool
    @State private var degree = 0.6
    @State private var coverage = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Button("Save") {}.calendarProminentButtonStyle()
                Button("Cancel") {}.buttonStyle(.bordered)
                Button("Delete", role: .destructive) {}.buttonStyle(.bordered).tint(.red)
            }
            Slider(value: $degree).labelsHidden()
            Picker("Coverage", selection: $coverage) {
                Text("Whole session").tag(0)
                Text("Part of session").tag(1)
            }.pickerStyle(.segmented).labelsHidden()
        }
        .padding(16)
        .frame(width: 360, height: 180, alignment: .topLeading)
        .background(canvas
            ? (scheme == .dark ? AppBackgroundChoice.seaBlue : .beige).rgb!.color
            : Color(nsColor: .windowBackgroundColor))
        .calendarControlTint(onCalendarSurface: canvas)
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 0) {
                Rectangle().fill(Color(red: 62.0 / 255, green: 100.0 / 255, blue: 145.0 / 255))
                Rectangle().fill(Color(red: 247.0 / 255, green: 244.0 / 255, blue: 213.0 / 255))
            }.frame(width: 40, height: 20).accessibilityHidden(true)
        }
    }
}
