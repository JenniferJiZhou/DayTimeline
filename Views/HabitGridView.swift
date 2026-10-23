import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Habits as columns and days as rows. The habit header and the date column
/// stay pinned while the cells scroll in both directions, the same way the
/// Matrix grid pins its headers.
struct HabitGridView: View {
    static let rowHeight: CGFloat = 44
    static let columnWidth: CGFloat = 72
    static let dateColumnWidth: CGFloat = 64
    static let headerHeight: CGFloat = 52
    /// Rows left before an edge of the window when it grows by another 60 days.
    static let extensionThreshold = 15

    let store: HabitStore
    let today: HabitDay
    /// Changing this scrolls back to today.
    let scrollToTodayToken: Int
    let onExtendBackward: () -> Void
    let onExtendForward: () -> Void
    let onVisibleDaysChange: (HabitDay, HabitDay) -> Void

    @State private var scrollOffset: CGSize = .zero
    @State private var viewportSize: CGSize = .zero
    @State private var scrollController = HabitGridScrollController()
    @State private var hasPositioned = false
    @State private var editingCell: HabitCellKey?
    private let coordinateSpaceName = "HabitGridScrollSpace"

    private var days: [HabitDay] {
        guard let window = store.window else { return [] }
        return HabitDatePolicy.days(from: window.first, through: window.last)
    }

    private var habits: [HabitSnapshot] { store.activeHabits }

    var body: some View {
        let days = days
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    scrollContent(days: days, viewport: viewport.size)
                }
                .onAppear {
                    viewportSize = viewport.size
                    scrollToToday(proxy)
                }
                .onChange(of: viewport.size) { _, size in viewportSize = size }
                .onChange(of: scrollToTodayToken) { _, _ in scrollToToday(proxy) }
            }
        }
        .coordinateSpace(name: coordinateSpaceName)
        .modifier(HabitGridIOSPreferenceOffsetModifier(scrollOffset: $scrollOffset))
        .overlay(alignment: .topLeading) { habitHeaderOverlay }
        .overlay(alignment: .topLeading) { dateColumnOverlay(days: days) }
        .overlay(alignment: .topLeading) { cornerOverlay }
        .clipped()
        .onChange(of: scrollOffset) { _, _ in reportVisibleDays(days) }
        .onChange(of: store.window) { old, new in
            compensateForPrependedDays(from: old?.first, to: new?.first)
        }
    }

    // MARK: Content

    private func scrollContent(days: [HabitDay], viewport: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            // Keep the differently sized header out of the lazy row estimator.
            // The pinned dates use exact 44pt rows; mixed lazy child heights
            // otherwise shift cells after scrollToToday or window expansion.
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: Self.headerHeight)
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(days, id: \.key) { day in
                        row(for: day)
                            .id(day.key)
                    }
                }
            }
            scrollMarkers
        }
        .frame(minWidth: max(gridWidth, viewport.width), alignment: .topLeading)
    }

    private func row(for day: HabitDay) -> some View {
        let isFuture = HabitDatePolicy.isFuture(day, today: today)
        return HStack(spacing: 0) {
            Color.clear.frame(width: Self.dateColumnWidth, height: Self.rowHeight)
            ForEach(habits) { habit in
                HabitGridCell(
                    store: store,
                    habit: habit,
                    day: day,
                    entry: store.recordedEntry(habitID: habit.id, day: day),
                    isFuture: isFuture,
                    editingCell: $editingCell
                )
                .frame(width: Self.columnWidth, height: Self.rowHeight)
                .habitGridLines()
            }
            Spacer(minLength: 0)
        }
        .frame(height: Self.rowHeight)
        .background(day == today ? Self.todayTint : Color.clear)
        .habitGridBottomLine()
    }

    @ViewBuilder
    private var scrollMarkers: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .named(coordinateSpaceName)).origin
            Color.clear.preference(
                key: HabitGridScrollOffsetPreferenceKey.self,
                value: CGSize(width: origin.x, height: origin.y)
            )
        }
        .frame(width: 1, height: 1)
        HabitGridScrollBridge(controller: scrollController, offset: $scrollOffset)
            .frame(width: 1, height: 1)
    }

    // MARK: Pinned headers

    private var habitHeaderOverlay: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.dateColumnWidth)
            ForEach(habits) { habit in
                VStack(spacing: 4) {
                    Circle()
                        .fill(Color(habitHex: habit.colorHex))
                        .frame(width: 8, height: 8)
                    Text(habit.title)
                        .font(AppTypography.text(.caption, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 4)
                .frame(width: Self.columnWidth, height: Self.headerHeight)
                .habitGridLines()
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
        .offset(x: scrollOffset.width)
        .frame(height: Self.headerHeight, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.background)
        .habitGridBottomLine()
    }

    /// Only the labels near the visible rows are drawn; rows have a fixed height.
    private func dateColumnOverlay(days: [HabitDay]) -> some View {
        let range = visibleRowRange(count: days.count, padding: 4)
        return ZStack(alignment: .topLeading) {
            ForEach(range, id: \.self) { index in
                let day = days[index]
                Text(HabitDatePolicy.displayLabel(day))
                    .font(AppTypography.text(.callout, weight: day == today ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(day == today ? Color.accentColor : .primary)
                    .frame(width: Self.dateColumnWidth, height: Self.rowHeight)
                    .background(day == today ? Self.todayTint : Color.clear)
                    .habitGridBottomLine()
                    .offset(y: Self.headerHeight + CGFloat(index) * Self.rowHeight + scrollOffset.height)
                    .accessibilityLabel(HabitDatePolicy.fullTitle(day))
            }
        }
        .frame(width: Self.dateColumnWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(.background)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Self.lineColor).frame(width: 0.5)
        }
        .clipped()
    }

    private var cornerOverlay: some View {
        Color.clear
            .frame(width: Self.dateColumnWidth, height: Self.headerHeight)
            .background(.background)
            .habitGridLines()
    }

    // MARK: Scrolling

    private var gridWidth: CGFloat {
        Self.dateColumnWidth + CGFloat(habits.count) * Self.columnWidth
    }

    private func visibleRowRange(count: Int, padding: Int = 0) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let top = -scrollOffset.height
        let height = max(viewportSize.height - Self.headerHeight, Self.rowHeight)
        let first = Int((top / Self.rowHeight).rounded(.down)) - padding
        let last = Int(((top + height) / Self.rowHeight).rounded(.up)) + padding
        let lower = min(max(first, 0), count)
        let upper = min(max(last, lower), count)
        return lower..<upper
    }

    private func scrollToToday(_ proxy: ScrollViewProxy) {
        guard store.window != nil else { return }
        hasPositioned = false
        DispatchQueue.main.async {
            proxy.scrollTo(today.key, anchor: UnitPoint(x: 0, y: 0.4))
            DispatchQueue.main.async { hasPositioned = true }
        }
    }

    private func reportVisibleDays(_ days: [HabitDay]) {
        let range = visibleRowRange(count: days.count)
        guard !range.isEmpty else { return }
        onVisibleDaysChange(days[range.lowerBound], days[range.upperBound - 1])
        guard hasPositioned else { return }
        if range.lowerBound < Self.extensionThreshold {
            hasPositioned = false
            onExtendBackward()
        } else if range.upperBound > days.count - Self.extensionThreshold {
            hasPositioned = false
            onExtendForward()
        }
    }

    /// Days added above the visible rows push the content down by an exact
    /// number of rows; shifting the scroll position by the same amount keeps
    /// the rows on screen from moving.
    private func compensateForPrependedDays(from old: HabitDay?, to new: HabitDay?) {
        defer { DispatchQueue.main.async { hasPositioned = true } }
        guard let old, let new, new < old else { return }
        let added = HabitDatePolicy.days(from: new, through: old).count - 1
        let shift = CGFloat(added) * Self.rowHeight
        DispatchQueue.main.async {
            scrollController.shiftVertically(by: shift)
        }
    }

    static let todayTint = Color.accentColor.opacity(0.09)
    static let lineColor = Color.secondary.opacity(0.14)
}

private struct HabitGridCell: View {
    let store: HabitStore
    let habit: HabitSnapshot
    let day: HabitDay
    let entry: HabitEntrySnapshot?
    let isFuture: Bool
    @Binding var editingCell: HabitCellKey?

    private var key: HabitCellKey { HabitCellKey(habitID: habit.id, day: day) }

    var body: some View {
        Button(action: activate) {
            ZStack {
                if let entry {
                    if entry.isCompleted {
                        HabitDotView(
                            size: entry.dotSize,
                            color: Color(habitHex: habit.colorHex),
                            hasNote: entry.hasNote
                        )
                    } else {
                        HabitIncompleteMark(hasNote: entry.hasNote)
                    }
                }
            }
            .frame(width: HabitDotView.cellSide, height: HabitDotView.cellSide)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .contextMenu {
            if !isFuture {
                Button("Mark Completed", systemImage: "checkmark.circle") {
                    try? store.checkIn(habitID: habit.id, day: day)
                }
                Button("Mark Incomplete", systemImage: "circle.circle") {
                    try? store.markIncomplete(habitID: habit.id, day: day)
                }
                if entry != nil {
                    Divider()
                    Button("Edit…", systemImage: "pencil") { editingCell = key }
                }
            }
        }
        .accessibilityLabel(HabitCellAccessibility.label(habitTitle: habit.title, day: day))
        .accessibilityValue(HabitCellAccessibility.value(for: entry, isFuture: isFuture))
        .habitEntryEditor(isPresented: Binding(
            get: { editingCell == key && entry != nil },
            set: { if !$0, editingCell == key { editingCell = nil } }
        )) {
            if let entry {
                HabitEntryEditor(store: store, habit: habit, entry: entry)
            }
        }
    }

    /// An empty cell checks in; either recorded mark opens its editor.
    private func activate() {
        guard !isFuture else { return }
        if entry == nil {
            try? store.checkIn(habitID: habit.id, day: day)
        } else {
            editingCell = key
        }
    }
}

private extension View {
    func habitGridLines() -> some View {
        overlay(alignment: .trailing) {
            Rectangle().fill(HabitGridView.lineColor).frame(width: 0.5)
        }
    }

    func habitGridBottomLine() -> some View {
        overlay(alignment: .bottom) {
            Rectangle().fill(HabitGridView.lineColor).frame(height: 0.5)
        }
    }
}

struct HabitGridScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGSize = .zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

/// iOS reads the scroll offset from the content marker's preference; macOS
/// reads it from the NSScrollView (see HabitGridScrollBridge).
private struct HabitGridIOSPreferenceOffsetModifier: ViewModifier {
    @Binding var scrollOffset: CGSize

    @ViewBuilder
    func body(content: Content) -> some View {
#if os(macOS)
        content
#else
        content.onPreferenceChange(HabitGridScrollOffsetPreferenceKey.self) {
            scrollOffset = $0
        }
#endif
    }
}

/// Holds the grid's platform scroll view so the grid can shift it by an exact
/// amount after days are added above the visible rows.
@MainActor
final class HabitGridScrollController {
    #if os(iOS)
    weak var scrollView: UIScrollView?
    #else
    weak var scrollView: NSScrollView?
    #endif

    func shiftVertically(by delta: CGFloat) {
        guard delta != 0, let scrollView else { return }
        #if os(iOS)
        scrollView.layoutIfNeeded()
        var offset = scrollView.contentOffset
        offset.y += delta
        scrollView.setContentOffset(offset, animated: false)
        #else
        scrollView.layoutSubtreeIfNeeded()
        let clipView = scrollView.contentView
        var origin = clipView.bounds.origin
        origin.y += (scrollView.documentView?.isFlipped ?? true) ? delta : -delta
        clipView.scroll(to: origin)
        scrollView.reflectScrolledClipView(clipView)
        #endif
    }
}

#if os(iOS)
private struct HabitGridScrollBridge: UIViewRepresentable {
    let controller: HabitGridScrollController
    @Binding var offset: CGSize

    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.onAttach = { [weak controller] scrollView in controller?.scrollView = scrollView }
        return view
    }

    func updateUIView(_ view: FinderView, context: Context) {}

    final class FinderView: UIView {
        var onAttach: ((UIScrollView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            if let scrollView = sequence(first: superview, next: { $0?.superview })
                .compactMap({ $0 as? UIScrollView })
                .first {
                onAttach?(scrollView)
            }
        }
    }
}
#else
/// Finds the enclosing NSScrollView, publishes its offset for the pinned
/// headers (as MatrixGridView does), and hands it to the controller.
private struct HabitGridScrollBridge: NSViewRepresentable {
    let controller: HabitGridScrollController
    @Binding var offset: CGSize

    func makeCoordinator() -> Coordinator { Coordinator(offset: $offset, controller: controller) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { context.coordinator.attach(to: view) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.offset = $offset
        DispatchQueue.main.async { context.coordinator.attach(to: view) }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator {
        var offset: Binding<CGSize>
        private let controller: HabitGridScrollController
        private weak var scrollView: NSScrollView?
        private weak var contentOriginMarker: NSView?
        private var observer: NSObjectProtocol?

        init(offset: Binding<CGSize>, controller: HabitGridScrollController) {
            self.offset = offset
            self.controller = controller
        }

        func attach(to view: NSView) {
            guard let found = sequence(first: view.superview, next: { $0?.superview })
                    .compactMap({ $0 as? NSScrollView })
                    .first
            else { return }
            controller.scrollView = found
            if scrollView === found {
                contentOriginMarker = view
                publish()
                return
            }
            detach()
            scrollView = found
            contentOriginMarker = view
            found.contentView.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: found.contentView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.publish() }
            }
            publish()
        }

        func detach() {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
            }
            observer = nil
            contentOriginMarker = nil
            scrollView = nil
        }

        private func publish() {
            guard let scrollView, let contentOriginMarker else { return }
            let value = MatrixGridPinnedHeaderOffset.offset(
                contentOriginMarker: contentOriginMarker,
                in: scrollView
            )
            // Bounds notifications can arrive during SwiftUI's layout pass.
            // Publish afterwards so the initial scrollTo update is not lost.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.offset.wrappedValue != value else { return }
                self.offset.wrappedValue = value
            }
        }
    }
}
#endif
