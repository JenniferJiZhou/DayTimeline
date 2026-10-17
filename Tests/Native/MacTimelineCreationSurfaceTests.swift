import AppKit
import SwiftUI

@main enum MacTimelineCreationSurfaceTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 360),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        window.contentView!.addSubview(scroll)
        let surface = MacTimelineCreationView(frame: CGRect(x: 0, y: 0, width: 300, height: 1400))
        scroll.documentView = surface
        scroll.contentInsets.top = 40
        var taps: [CGFloat] = []
        var changes: [(CGFloat, CGFloat)] = []
        var completed: [(CGFloat, CGFloat)] = []
        var cancelled = 0
        surface.onTap = { taps.append($0) }
        surface.onChange = { changes.append(($0, $1)) }
        surface.onEnd = { completed.append(($0, $1)) }
        surface.onCancel = { cancelled += 1 }

        func moveScroll(to y: CGFloat) {
            scroll.contentView.scroll(to: CGPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        func point(_ y: CGFloat) -> CGPoint { surface.convert(CGPoint(x: 100, y: y), to: nil) }
        func event(_ type: NSEvent.EventType, _ location: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        moveScroll(to: 200)
        surface.mouseDown(with: event(.leftMouseDown, point(350)))
        surface.mouseUp(with: event(.leftMouseUp, point(350)))
        precondition(taps == [350], "A plain click must still create at the clicked time")
        precondition(changes.isEmpty && completed.isEmpty)

        surface.mouseDown(with: event(.leftMouseDown, point(300)))
        let heldBottom = point(500)
        surface.mouseDragged(with: event(.leftMouseDragged, heldBottom))
        precondition(changes.last?.0 == 300 && changes.last?.1 == 500)
        for _ in 0..<10 { surface.advanceDrag(at: heldBottom, elapsed: 1.0 / 60) }
        precondition(abs(scroll.contentView.bounds.minY - 280) < 0.001,
                     "The native clip must scroll while the pointer stays at the bottom edge")
        precondition(changes.last?.0 == 300 && abs(changes.last!.1 - 580) < 0.001,
                     "Autoscroll must extend the end without moving the original start")
        for _ in 0..<200 { surface.advanceDrag(at: heldBottom, elapsed: 1.0 / 60) }
        precondition(abs(scroll.contentView.bounds.minY - 1100) < 0.001)
        precondition(changes.last?.1 == 1400, "Selection must stop at the displayed day's end")
        surface.mouseUp(with: event(.leftMouseUp, heldBottom))
        precondition(completed.count == 1 && completed[0].0 == 300 && completed[0].1 == 1400)
        let countAfterRelease = changes.count
        surface.advanceDrag(at: heldBottom, elapsed: 1.0 / 60)
        precondition(changes.count == countAfterRelease && scroll.contentView.bounds.minY == 1100,
                     "No autoscroll or selection updates may continue after release")

        moveScroll(to: 800)
        surface.mouseDown(with: event(.leftMouseDown, point(1000)))
        let heldTop = point(840)
        surface.mouseDragged(with: event(.leftMouseDragged, heldTop))
        for _ in 0..<10 { surface.advanceDrag(at: heldTop, elapsed: 1.0 / 60) }
        precondition(abs(scroll.contentView.bounds.minY - 720) < 0.001)
        precondition(changes.last?.0 == 1000 && abs(changes.last!.1 - 760) < 0.001,
                     "Upward creation must respect the calendar's overlaid header inset")
        surface.cancelOperation(nil)
        let countAfterCancel = changes.count
        surface.advanceDrag(at: heldTop, elapsed: 1.0 / 60)
        precondition(cancelled == 1 && completed.count == 1 && changes.count == countAfterCancel)

        surface.mouseDown(with: event(.leftMouseDown, point(850)))
        surface.mouseDragged(with: event(.leftMouseDragged, point(950)))
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        precondition(cancelled == 2 && completed.count == 1,
                     "Switching away from the window must cancel an unfinished creation")

        // Exercise the real timer as well as deterministic advanceDrag steps.
        // The window stays unshown; position it so the unchanged system pointer
        // projects just inside this owned scroll view's bottom edge.
        let pointer = NSEvent.mouseLocation
        window.setFrameOrigin(CGPoint(x: pointer.x - 150, y: pointer.y - 1))
        moveScroll(to: 200)
        let pulsePoint = window.mouseLocationOutsideOfEventStream
        let pulseY = surface.convert(pulsePoint, from: nil).y
        surface.mouseDown(with: event(.leftMouseDown, point(pulseY - 100)))
        surface.mouseDragged(with: event(.leftMouseDragged, pulsePoint))
        let pulseStart = scroll.contentView.bounds.minY
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        precondition(scroll.contentView.bounds.minY > pulseStart,
                     "The real drag pulse must keep scrolling without a new mouseDragged event")
        surface.mouseUp(with: event(.leftMouseUp, pulsePoint))
        let releasedOffset = scroll.contentView.bounds.minY
        let releasedCompletions = completed.count
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        precondition(completed.count == releasedCompletions && completed.count == 2
            && scroll.contentView.bounds.minY == releasedOffset,
            "Release must commit exactly once and invalidate the running pulse")

        // Day/Compare use SwiftUI content margins, rather than the Week
        // container's direct contentInsets. Exercise that actual bridge.
        let hosted = NSHostingView(rootView: ScrollView {
            MacTimelineCreationSurface(onTap: { _ in }, onChange: { _, _ in },
                onEnd: { _, _ in }, onCancel: {})
                .frame(width: 300, height: 1400)
                .padding(.vertical, 16)
        }.contentMargins(.top, 92, for: .scrollContent))
        window.contentView = hosted
        hosted.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        let hostedSurface = descendants(of: hosted).compactMap { $0 as? MacTimelineCreationView }.first!
        let hostedScroll = hostedSurface.enclosingScrollView!
        precondition(abs(hostedScroll.contentInsets.top - 92) < 0.01,
                     "The visible Day header margin must reach the native edge-scroll geometry")
        print("PASS: native click, stationary-edge extension, anchor stability, bounds, release and cancellation")
    }

    @MainActor private static func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
