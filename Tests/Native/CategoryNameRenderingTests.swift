import AppKit
import SwiftData
import SwiftUI
import Vision
@testable import DayTimeline

@MainActor @main enum CategoryNameRenderingTests {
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
        let path = "Parentcategory / Research"
        let category = LifeCategory(id: UUID(), name: path, symbolName: "book", colorName: "blue", sortOrder: 0)
        let deadlineCategory = DeadlineCategory(id: UUID(), name: path, symbolName: "book", colorName: "blue", sortOrder: 0, parentCategoryId: UUID())
        let focusItem = PersistedFocusItem(title: path, categoryName: path, categorySymbolName: "book",
            categoryColorName: "blue", sourceKindRawValue: "category", timerModeRawValue: "stopwatch", sortOrder: 0)
        let timer = PersistedActiveTimer(modeRawValue: "stopwatch", activeTimerMode: .focus,
            title: path, categoryName: path, stateRawValue: "paused")
        container.mainContext.insert(focusItem)
        container.mainContext.insert(timer)
        try container.mainContext.save()

        try await verifyText(LifeCategoryPickerControl(selectedCategory: .constant(category), fallbackCategories: [category])
            .padding(24).modelContainer(container), name: "life-picker", size: CGSize(width: 600, height: 120))
        try await verifyText(DeadlineCategoryPickerControl(selectedCategory: .constant(deadlineCategory), fallbackCategories: [deadlineCategory])
            .padding(24).modelContainer(container), name: "deadline-picker", size: CGSize(width: 600, height: 120))
        try await verifyText(FocusItemCardView(item: focusItem, onStart: {}, onOpenDetail: {})
            .padding(24), name: "focus-card", size: CGSize(width: 600, height: 150))
        try await verifyText(ActiveTimerView(timer: timer).modelContainer(container),
            name: "active-timer", size: CGSize(width: 820, height: 640))
        try await verifyText(TimelineBlockView(title: path, category: category, startTime: .now,
            endTime: .now.addingTimeInterval(3600), locationName: nil, linkedKind: nil,
            linkedDisplayMetadata: nil, primaryColorOverride: nil, primaryRGBOverride: nil,
            stableIdentifier: "category-display-test", kind: .actual, availableHeight: 120, onTap: nil)
            .frame(height: 120).padding(24), name: "timeline-block", size: CGSize(width: 600, height: 168))

        let freshContext = ModelContext(container)
        let savedItem = try freshContext.fetch(FetchDescriptor<PersistedFocusItem>()).first!
        let savedTimer = try freshContext.fetch(FetchDescriptor<PersistedActiveTimer>()).first!
        precondition(savedItem.categoryName == path && savedItem.title == path)
        precondition(savedTimer.categoryName == path && savedTimer.title == path)
        print("PASS: real pickers, focus card, running timer and timeline show leaf names; stored paths remain intact")
    }

    static func verifyText<V: View>(_ view: V, name: String, size: CGSize) async throws {
        let root = view.environment(\.colorScheme, .light)
            .frame(width: size.width, height: size.height).background(.white)
            .transaction { $0.animation = nil; $0.disablesAnimations = true }
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        for _ in 0..<12 { try await Task.sleep(for: .milliseconds(25)) }
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if let directory = ProcessInfo.processInfo.environment["CATEGORY_NAME_ARTIFACTS"] {
            try bitmap.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.004
        try VNImageRequestHandler(cgImage: bitmap.cgImage!, options: [:]).perform([request])
        let text = request.results!.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ").lowercased()
        print("\(name): \(text)")
        precondition(text.contains("research") && !text.contains("parentcategory"),
            "\(name) must show only the subcategory, not the stored parent path: \(text)")
    }
}
