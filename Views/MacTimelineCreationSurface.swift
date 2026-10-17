#if os(macOS)
import AppKit
import SwiftUI

/// The empty calendar surface owns mouse tracking, while its enclosing native
/// scroll view owns scrolling. No timer runs outside an active creation drag.
struct MacTimelineCreationSurface: NSViewRepresentable {
    var bottomOcclusion: CGFloat = 0
    var onTap: (CGFloat) -> Void
    var onChange: (CGFloat, CGFloat) -> Void
    var onEnd: (CGFloat, CGFloat) -> Void
    var onCancel: () -> Void

    func makeNSView(context: Context) -> MacTimelineCreationView { MacTimelineCreationView() }

    func updateNSView(_ view: MacTimelineCreationView, context: Context) {
        view.bottomOcclusion = bottomOcclusion
        view.onTap = onTap
        view.onChange = onChange
        view.onEnd = onEnd
        view.onCancel = onCancel
    }

    static func dismantleNSView(_ view: MacTimelineCreationView, coordinator: ()) {
        view.stopTracking(notify: false)
    }
}

final class MacTimelineCreationView: NSView {
    var bottomOcclusion: CGFloat = 0
    var onTap: (CGFloat) -> Void = { _ in }
    var onChange: (CGFloat, CGFloat) -> Void = { _, _ in }
    var onEnd: (CGFloat, CGFloat) -> Void = { _, _ in }
    var onCancel: () -> Void = {}
    private var downPoint: CGPoint?
    private var downWindowPoint: CGPoint?
    private var isDragging = false
    private var pulse: Timer?
    private var windowObserver: NSObjectProtocol?
    private var lastPulseTime: TimeInterval = 0

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    deinit {
        pulse?.invalidate()
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
    }

    override func mouseDown(with event: NSEvent) {
        stopTracking(notify: false)
        downPoint = convert(event.locationInWindow, from: nil)
        downWindowPoint = event.locationInWindow
        window?.makeFirstResponder(self)
    }

    override func mouseDragged(with event: NSEvent) {
        advanceDrag(at: event.locationInWindow, elapsed: 0)
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = downPoint else { return }
        let end = boundedY(convert(event.locationInWindow, from: nil).y)
        let didDrag = isDragging
        stopTracking(notify: false)
        if didDrag { onEnd(boundedY(start.y), end) }
        else { onTap(end) }
    }

    override func cancelOperation(_ sender: Any?) { stopTracking(notify: true) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cancelOperation(nil) }
        else { super.keyDown(with: event) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopTracking(notify: false) }
    }

    func advanceDrag(at windowPoint: CGPoint, elapsed: TimeInterval) {
        guard let start = downPoint, let initialWindowPoint = downWindowPoint else { return }
        if !isDragging {
            guard hypot(windowPoint.x - initialWindowPoint.x, windowPoint.y - initialWindowPoint.y) >= 6 else { return }
            isDragging = true
            startPulse()
        }
        if let scroll = enclosingScrollView, let document = scroll.documentView {
            let clip = scroll.contentView
            var viewport = convert(clip.bounds, from: clip)
            let top = max(scroll.contentInsets.top, 0)
            let bottom = max(scroll.contentInsets.bottom, bottomOcclusion)
            viewport.origin.y += top
            viewport.size.height = max(0, viewport.height - top - bottom)
            let pointer = convert(windowPoint, from: nil)
            let velocity = TimelineCreationAutoscrollPolicy.velocity(pointerY: pointer.y, viewport: viewport)
            let offset = TimelineCreationAutoscrollPolicy.offset(from: clip.bounds.minY,
                velocity: velocity, elapsed: elapsed, minimum: -top,
                maximum: max(-top, document.bounds.height - clip.bounds.height + scroll.contentInsets.bottom))
            if abs(offset - clip.bounds.minY) > 0.001 {
                clip.scroll(to: CGPoint(x: clip.bounds.minX, y: offset))
                scroll.reflectScrolledClipView(clip)
            }
        }
        // Convert again after moving the clip. The start is an immutable
        // content coordinate; the current end includes all scrolled distance.
        onChange(boundedY(start.y), boundedY(convert(windowPoint, from: nil).y))
    }

    func stopTracking(notify: Bool) {
        let wasDragging = isDragging
        pulse?.invalidate()
        pulse = nil
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        windowObserver = nil
        downPoint = nil
        downWindowPoint = nil
        isDragging = false
        if notify && wasDragging { onCancel() }
    }

    private func boundedY(_ y: CGFloat) -> CGFloat { min(max(y, 0), bounds.height) }

    private func startPulse() {
        guard pulse == nil, let window else { return }
        windowObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
            object: window, queue: .main) { [weak self] _ in self?.stopTracking(notify: true) }
        lastPulseTime = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self, let window = self.window else { return }
            // mouseUp owns completion. Polling the global button state here
            // can race the queued mouseUp and cancel a valid selection.
            let now = ProcessInfo.processInfo.systemUptime
            let elapsed = now - self.lastPulseTime
            self.lastPulseTime = now
            self.advanceDrag(at: window.mouseLocationOutsideOfEventStream, elapsed: elapsed)
        }
        pulse = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}
#endif
