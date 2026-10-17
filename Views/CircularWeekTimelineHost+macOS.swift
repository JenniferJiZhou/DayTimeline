#if os(macOS)
import AppKit
import SwiftUI

private final class FlippedCircularWeekView: NSView {
    override var isFlipped: Bool { true }
}

private final class CircularWeekHourMarginView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class CircularWeekHeaderClipView: NSView {
    var acceptsPoint: ((CGPoint) -> Bool)?
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard acceptsPoint?(local) != false else { return nil }
        return super.hitTest(point)
    }
}

private final class CircularWeekVerticalScrollView: NSScrollView {
    var onHorizontalEvent: ((NSEvent) -> Void)?
    private var isRoutingPhasedHorizontalGesture = false

    override func scrollWheel(with event: NSEvent) {
        if isRoutingPhasedHorizontalGesture {
            onHorizontalEvent?(event)
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                isRoutingPhasedHorizontalGesture = false
            }
            return
        }

        let horizontal = abs(event.scrollingDeltaX)
        let vertical = abs(event.scrollingDeltaY)
        if horizontal >= vertical * CircularWeekCarouselPolicy.horizontalDominance,
           horizontal > 0 {
            if event.phase.contains(.began) {
                isRoutingPhasedHorizontalGesture = true
            }
            onHorizontalEvent?(event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

struct PlatformCircularWeekTimelineHost: NSViewRepresentable {
    var pages: [CircularWeekPageBands]
    var initialPosition: CGFloat
    var verticalRequest: CircularWeekVerticalRequest?
    var contentVersion: Int
    var isSessionDragging: Bool = false
    var callbacks: CircularWeekTimelineCallbacks
    var hourLabelConfiguration: MacWeekHourLabelConfiguration? = nil
    var topOverlayInset: CGFloat? = nil

    func makeNSView(context: Context) -> CircularWeekTimelineContainerView {
        let view = CircularWeekTimelineContainerView()
        view.topOverlayInset = topOverlayInset
        view.callbacks = callbacks
        view.isSessionDragging = isSessionDragging
        view.hourLabelConfiguration = hourLabelConfiguration
        view.setPages(pages, contentVersion: contentVersion)
        view.setExternalPosition(initialPosition)
        view.apply(verticalRequest)
        return view
    }

    func updateNSView(
        _ view: CircularWeekTimelineContainerView,
        context: Context
    ) {
        view.topOverlayInset = topOverlayInset
        view.callbacks = callbacks
        view.isSessionDragging = isSessionDragging
        view.hourLabelConfiguration = hourLabelConfiguration
        view.setPages(pages, contentVersion: contentVersion)
        view.setExternalPosition(initialPosition)
        view.apply(verticalRequest)
    }
}

final class CircularWeekTimelineContainerView: NSView {
    var topOverlayInset: CGFloat? {
        didSet { if topOverlayInset != oldValue { needsLayout = true } }
    }
    private var bodyHeaderInset: CGFloat = 0
    private var pendingVerticalRequest: CircularWeekVerticalRequest?
    var isSessionDragging = false
    var callbacks = CircularWeekTimelineCallbacks.none
    var hourLabelConfiguration: MacWeekHourLabelConfiguration? {
        didSet {
            if (hourLabelConfiguration == nil) != (oldValue == nil) { needsLayout = true }
            updateHourLabels()
        }
    }

    private var gridWidth: CGFloat {
        TimelineHourLabelLayout.gridWidth(in: bounds.width, reservingHourLabels: hourLabelConfiguration != nil)
    }
    private var outerEdgeTrim: CGFloat {
        hourLabelConfiguration == nil ? 0 : min(2, gridWidth)
    }
    private var isForwardingGutterScroll = false

    private let headerClipView = CircularWeekHeaderClipView()
    private let bodyScrollView = CircularWeekVerticalScrollView()
    private let bodyDocumentView = FlippedCircularWeekView()
    private let footerClipView = FlippedCircularWeekView()
    private let outerEdgeMasks = (0..<3).map { _ in CALayer() }
    private let hourLabels = MacTimelineHourLabelsView()
    private let hourMarginClipView = CircularWeekHourMarginView()
    private let hourMarginBackground = NSHostingView(rootView: AnyView(EmptyView()))
    private var appliedHourMarginDay: Date?
    private var appliedHourMarginConfiguration: MacWeekHourLabelConfiguration?
    private var hourMarginAnimationTimer: Timer?
    private var headerHosts: [NSHostingView<AnyView>] = []
    private var bodyHosts: [NSHostingView<AnyView>] = []
    private var footerHosts: [NSHostingView<AnyView>] = []
    private var hostKeys: [CircularWeekPageRenderKey?] = Array(
        repeating: nil,
        count: 3
    )
    private var pages: [CircularWeekPageBands] = []
    private var logicalPosition: CGFloat = 0
    private var gestureStartPosition: CGFloat = 0
    private var lastReportedAnchor: Int?
    private var lastIntentDirection: HorizontalWeekDirection?
    private var appliedContentVersion: Int?
    private var appliedVerticalRequestID: UUID?
    private var isTrackingHorizontally = false
    private var verticalObserver: NSObjectProtocol?
    private var finishWorkItem: DispatchWorkItem?
    private struct VelocitySample {
        var timestamp: TimeInterval
        var x: CGFloat
        var y: CGFloat
    }
    private var velocitySamples: [VelocitySample] = []
    private var lastEventTimestamp: TimeInterval?
    private var pendingHorizontalDeltaX: CGFloat = 0
    private var pendingHorizontalDeltaY: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        headerClipView.acceptsPoint = { [weak self] point in
            guard let self else { return false }
            for slot in self.pages.indices {
                let frame = self.headerHosts[slot].frame
                if frame.contains(point) {
                    return CircularWeekHeaderHitPolicy.contains(
                        CGPoint(x: point.x - frame.minX, y: point.y - frame.minY),
                        width: frame.width,
                        dayHeights: self.pages[slot].headerHitHeights,
                        fallbackHeight: frame.height
                    )
                }
            }
            return false
        }
        [headerClipView, footerClipView].forEach {
            $0.wantsLayer = true
            $0.layer?.masksToBounds = true
        }
        for (view, edgeMask) in zip([headerClipView, bodyScrollView, footerClipView], outerEdgeMasks) {
            view.wantsLayer = true
            edgeMask.backgroundColor = NSColor.black.cgColor
            view.layer?.mask = edgeMask
        }
        hourMarginClipView.identifier = NSUserInterfaceItemIdentifier("timelineHourMargin")
        hourMarginClipView.wantsLayer = true
        hourMarginClipView.layer?.masksToBounds = true
        hourMarginBackground.safeAreaRegions = []
        hourMarginClipView.addSubview(hourMarginBackground)

        bodyScrollView.documentView = bodyDocumentView
        bodyScrollView.automaticallyAdjustsContentInsets = false
        bodyScrollView.drawsBackground = false
        bodyScrollView.hasHorizontalScroller = false
        bodyScrollView.hasVerticalScroller = false
        bodyScrollView.horizontalScrollElasticity = .none
        bodyScrollView.verticalScrollElasticity = .automatic
        bodyScrollView.contentView.postsBoundsChangedNotifications = true
        bodyScrollView.onHorizontalEvent = { [weak self] event in
            self?.handleHorizontalScroll(event)
        }

        addSubview(bodyScrollView)
        addSubview(hourMarginClipView)
        addSubview(hourLabels)
        addSubview(headerClipView)
        addSubview(footerClipView)

        for _ in 0..<3 {
            let header = makeHost()
            let body = makeHost()
            let footer = makeHost()
            headerClipView.addSubview(header)
            bodyDocumentView.addSubview(body)
            footerClipView.addSubview(footer)
            headerHosts.append(header)
            bodyHosts.append(body)
            footerHosts.append(footer)
        }

        verticalObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: bodyScrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.synchronizeHourLabelOffset()
            self.callbacks.onVerticalOffsetChanged(
                self.bodyScrollView.contentView.bounds.origin.y
            )
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard hourLabelConfiguration != nil, point.x >= gridWidth, !isForwardingGutterScroll else {
            super.scrollWheel(with: event)
            return
        }
        isForwardingGutterScroll = true
        defer { isForwardingGutterScroll = false }
        bodyScrollView.scrollWheel(with: event)
    }

    override func layout() {
        super.layout()
        let headerHeight = pages.map(\.headerHeight).max() ?? 0
        let headerSurfaceHeight = pages.compactMap(\.headerSurfaceHeight).max()
            ?? headerHeight
        let footerHeight = pages.map(\.footerHeight).max() ?? 0
        let overlayLayout = CircularWeekOverlayLayoutPolicy.layout(
            containerHeight: bounds.height,
            headerHeight: headerHeight,
            headerSurfaceHeight: headerSurfaceHeight,
            footerHeight: footerHeight,
            topOverlayInset: topOverlayInset
        )
        headerClipView.frame = CGRect(
            x: 0,
            y: overlayLayout.headerOriginY,
            width: gridWidth,
            height: overlayLayout.headerHeight
        )
        bodyScrollView.frame = CGRect(
            x: 0,
            y: overlayLayout.bodyOriginY,
            width: gridWidth,
            height: overlayLayout.bodyHeight
        )
        let hourLabelTop = max(bodyScrollView.frame.minY, overlayLayout.headerOriginY + headerSurfaceHeight)
        // Digits stay outside the grid; the margin underneath continues the
        // rightmost visible day's existing past/future background.
        hourLabels.frame = CGRect(x: gridWidth, y: hourLabelTop,
            width: max(0, bounds.width - gridWidth), height: max(0, bodyScrollView.frame.maxY - hourLabelTop))
        let edgeTrim = outerEdgeTrim
        hourMarginClipView.frame = CGRect(x: gridWidth - edgeTrim, y: hourLabels.frame.minY,
            width: hourLabels.frame.width + edgeTrim, height: hourLabels.frame.height)
        footerClipView.frame = CGRect(
            x: 0,
            y: overlayLayout.footerOriginY,
            width: gridWidth,
            height: overlayLayout.footerHeight
        )
        let bodyHeight = pages.map(\.bodyHeight).max() ?? 0
        bodyDocumentView.frame = CGRect(
            x: 0,
            y: 0,
            width: gridWidth,
            height: bodyHeight
        )
        // Clip only the outermost separator. The already-matching margin
        // extends underneath it, so this leaves no differently colored seam.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (view, edgeMask) in zip([headerClipView, bodyScrollView, footerClipView], outerEdgeMasks) {
            edgeMask.frame = CGRect(x: 0, y: 0, width: max(0, view.bounds.width - edgeTrim),
                                    height: view.bounds.height)
        }
        CATransaction.commit()
        let newInset = topOverlayInset.map { max($0, 0) + max(headerSurfaceHeight, 0) } ?? 0
        if abs(newInset - bodyHeaderInset) > 0.5 {
            let logicalOffset = bodyScrollView.contentView.bounds.origin.y + bodyHeaderInset
            bodyHeaderInset = newInset
            bodyScrollView.contentInsets.top = newInset
            let offset = CalendarChromeLayoutPolicy.scrollOffset(for: logicalOffset, topInset: newInset,
                documentHeight: bodyHeight, viewportHeight: bodyScrollView.contentSize.height)
            bodyScrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
            bodyScrollView.reflectScrolledClipView(bodyScrollView.contentView)
        }
        applyHorizontalFrames(animated: false)
        if let request = pendingVerticalRequest {
            pendingVerticalRequest = nil
            applyLaidOutVerticalRequest(request)
        }
    }

    private var presentedWeekPosition: CGFloat {
        guard let page = pages.first, let host = bodyHosts.first,
              let position = TimelineHourLabelLayout.displayedWeekPosition(pageIndex: page.logicalIndex,
                pageOriginX: Double(host.layer?.presentation()?.frame.minX ?? host.frame.minX),
                viewportWidth: Double(gridWidth)) else { return logicalPosition }
        return CGFloat(position)
    }

    private func updateHourLabels(at displayedPosition: CGFloat? = nil) {
        let position = displayedPosition ?? (hourMarginAnimationTimer == nil ? logicalPosition : presentedWeekPosition)
        guard let configuration = hourLabelConfiguration,
              let dayOffset = TimelineHourLabelLayout.rightmostDayOffset(at: Double(position),
                trailingInset: Double(outerEdgeTrim), viewportWidth: Double(gridWidth)),
              let day = configuration.calendar.date(byAdding: .day, value: dayOffset,
                                                     to: configuration.weekZeroStart) else {
            hourLabels.isHidden = true
            hourMarginClipView.isHidden = true
            return
        }
        hourLabels.isHidden = false
        hourMarginClipView.isHidden = false
        hourLabels.configure(day: day, calendar: configuration.calendar, hourHeight: 56,
            background: configuration.background, temporalBackground: configuration.temporalBackground)
        if appliedHourMarginDay != day || appliedHourMarginConfiguration != configuration {
            appliedHourMarginDay = day
            appliedHourMarginConfiguration = configuration
            let choice = configuration.background == .system ? configuration.temporalBackground : .off
            hourMarginBackground.rootView = AnyView(TimelineView(.periodic(from: .now, by: 60)) { context in
                TimelineTemporalBackgroundLayer(choice: choice,
                    pastFraction: TimelineTemporalBackgroundPolicy.pastFraction(
                        for: day, comparedTo: context.date, calendar: configuration.calendar),
                    height: 24 * 56)
                    .frame(height: 24 * 56)
            })
        }
        synchronizeHourLabelOffset()
    }

    private func synchronizeHourLabelOffset() {
        let offset = bodyScrollView.contentView.bounds.origin.y
            + hourLabels.frame.minY - bodyScrollView.frame.minY
        hourLabels.setVerticalOffset(offset)
        let size = CGSize(width: hourMarginClipView.bounds.width, height: 24 * 56)
        if hourMarginBackground.frame.size != size { hourMarginBackground.setFrameSize(size) }
        let origin = CGPoint(x: 0, y: -offset)
        if hourMarginBackground.frame.origin != origin { hourMarginBackground.setFrameOrigin(origin) }
    }

    func setPages(_ newPages: [CircularWeekPageBands], contentVersion: Int) {
        let sorted = newPages.sorted { $0.logicalIndex < $1.logicalIndex }
        let oldKeys = pages.map(renderKey)
        let newKeys = sorted.map(renderKey)
        guard appliedContentVersion != contentVersion
                || oldKeys != newKeys else { return }
        appliedContentVersion = contentVersion
        let oldPages = pages
        let oldHeaderHosts = headerHosts
        let oldBodyHosts = bodyHosts
        let oldFooterHosts = footerHosts
        let oldHostKeys = hostKeys
        pages = Array(sorted.prefix(3))

        var unusedSlots = Array(0..<3)
        var reorderedHeaderHosts: [NSHostingView<AnyView>] = []
        var reorderedBodyHosts: [NSHostingView<AnyView>] = []
        var reorderedFooterHosts: [NSHostingView<AnyView>] = []
        var reorderedKeys: [CircularWeekPageRenderKey?] = []

        for page in pages {
            let matchingSlot = oldPages.firstIndex {
                $0.logicalIndex == page.logicalIndex
            }
            let sourceSlot = matchingSlot.flatMap {
                unusedSlots.contains($0) ? $0 : nil
            } ?? unusedSlots[0]
            unusedSlots.removeAll { $0 == sourceSlot }
            reorderedHeaderHosts.append(oldHeaderHosts[sourceSlot])
            reorderedBodyHosts.append(oldBodyHosts[sourceSlot])
            reorderedFooterHosts.append(oldFooterHosts[sourceSlot])
            reorderedKeys.append(oldHostKeys[sourceSlot])
        }
        for sourceSlot in unusedSlots {
            reorderedHeaderHosts.append(oldHeaderHosts[sourceSlot])
            reorderedBodyHosts.append(oldBodyHosts[sourceSlot])
            reorderedFooterHosts.append(oldFooterHosts[sourceSlot])
            reorderedKeys.append(oldHostKeys[sourceSlot])
        }
        headerHosts = reorderedHeaderHosts
        bodyHosts = reorderedBodyHosts
        footerHosts = reorderedFooterHosts
        hostKeys = reorderedKeys

        for slot in 0..<3 {
            guard pages.indices.contains(slot) else {
                headerHosts[slot].rootView = AnyView(EmptyView())
                bodyHosts[slot].rootView = AnyView(EmptyView())
                footerHosts[slot].rootView = AnyView(EmptyView())
                hostKeys[slot] = nil
                continue
            }
            let key = renderKey(for: pages[slot])
            guard hostKeys[slot] != key else { continue }
            headerHosts[slot].rootView = pages[slot].header
            bodyHosts[slot].rootView = pages[slot].body
            footerHosts[slot].rootView = pages[slot].footer
            hostKeys[slot] = key
        }
        needsLayout = true
    }

    private func renderKey(for page: CircularWeekPageBands) -> CircularWeekPageRenderKey {
        CircularWeekPageRenderKey(
            logicalIndex: page.logicalIndex,
            contentToken: page.contentToken,
            headerHeight: page.headerHeight,
            headerSurfaceHeight: page.headerSurfaceHeight,
            footerHeight: page.footerHeight
        )
    }

    func setExternalPosition(_ position: CGFloat) {
        guard !isTrackingHorizontally,
              abs(logicalPosition - position) > 0.0001 else { return }
        logicalPosition = position
        lastReportedAnchor = Int(floor(position))
        needsLayout = true
    }

    func apply(_ request: CircularWeekVerticalRequest?) {
        guard let request,
              request.id != appliedVerticalRequestID else { return }
        appliedVerticalRequestID = request.id
        pendingVerticalRequest = request
        needsLayout = true
    }

    private func applyLaidOutVerticalRequest(_ request: CircularWeekVerticalRequest) {
        let offset = CalendarChromeLayoutPolicy.scrollOffset(for: request.offset, topInset: bodyHeaderInset,
            documentHeight: bodyDocumentView.bounds.height, viewportHeight: bodyScrollView.contentSize.height)
        let target = NSPoint(x: 0, y: offset)
        if request.animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.20
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                bodyScrollView.contentView.animator().setBoundsOrigin(target)
            } completionHandler: { [weak self] in
                guard let self else { return }
                self.bodyScrollView.reflectScrolledClipView(
                    self.bodyScrollView.contentView
                )
            }
        } else {
            bodyScrollView.contentView.scroll(to: target)
            bodyScrollView.reflectScrolledClipView(bodyScrollView.contentView)
        }
    }

    private func handleHorizontalScroll(_ event: NSEvent) {
        guard !isSessionDragging, gridWidth > 0, event.momentumPhase == [] else { return }
        let now = event.timestamp
        if event.phase.contains(.began) {
            pendingHorizontalDeltaX = 0
            pendingHorizontalDeltaY = 0
            isTrackingHorizontally = false
            lastEventTimestamp = nil
        }
        let duration = max(
            now - (lastEventTimestamp ?? now - 1.0 / 60.0),
            1.0 / 240.0
        )
        lastEventTimestamp = now

        pendingHorizontalDeltaX += event.scrollingDeltaX
        pendingHorizontalDeltaY += event.scrollingDeltaY
        if !isTrackingHorizontally {
            let axis = CircularWeekCarouselPolicy.axis(
                totalX: pendingHorizontalDeltaX,
                totalY: pendingHorizontalDeltaY
            )
            guard axis != .vertical else {
                resetHorizontalTracking()
                return
            }
            guard axis == .horizontal else {
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    resetHorizontalTracking()
                } else if event.phase == [] {
                    scheduleMouseWheelFinish()
                }
                return
            }
            isTrackingHorizontally = true
            gestureStartPosition = logicalPosition
            velocitySamples.removeAll(keepingCapacity: true)
            lastIntentDirection = nil
        }

        let normalizedX = CircularWeekCarouselPolicy.logicalVelocity(
            physicalVelocityX: pendingHorizontalDeltaX,
            viewportWidth: gridWidth
        )
        pendingHorizontalDeltaX = 0
        pendingHorizontalDeltaY = 0
        logicalPosition += normalizedX
        velocitySamples.append(VelocitySample(
            timestamp: now,
            x: CircularWeekCarouselPolicy.logicalVelocity(
                physicalVelocityX: event.scrollingDeltaX,
                viewportWidth: gridWidth
            ) / duration,
            y: event.scrollingDeltaY / gridWidth / duration
        ))
        velocitySamples.removeAll { now - $0.timestamp > 0.08 }
        reportIntent(forLogicalVelocity: normalizedX)
        reportBoundaryIfNeeded()
        applyHorizontalFrames(animated: false)

        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            finishHorizontalInteraction()
        } else if event.phase == [] {
            scheduleMouseWheelFinish()
        }
    }

    private func scheduleMouseWheelFinish() {
        finishWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.finishHorizontalInteraction()
        }
        finishWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }

    private func finishHorizontalInteraction() {
        finishWorkItem?.cancel()
        finishWorkItem = nil
        guard isTrackingHorizontally else {
            resetHorizontalTracking()
            return
        }
        let recent = recentVelocity()
        let decision = CircularWeekCarouselPolicy.release(
            position: logicalPosition,
            startPosition: gestureStartPosition,
            velocityX: recent.x,
            velocityY: recent.y,
            direction: lastIntentDirection
        )

        switch decision {
        case let .settle(position):
            settleHorizontalPosition(position)

        case let .snapWeek(target):
            settleHorizontalPosition(CGFloat(target))
        }
    }

    private func settleHorizontalPosition(_ targetPosition: CGFloat) {
        logicalPosition = targetPosition
        applyHorizontalFrames(animated: true) { [weak self] in
            guard let self else { return }
            self.resetHorizontalTracking()
            self.lastReportedAnchor = Int(floor(targetPosition))
            self.callbacks.onPositionChanged(targetPosition)
            self.callbacks.onSettled(targetPosition)
        }
    }

    private func resetHorizontalTracking() {
        finishWorkItem?.cancel()
        finishWorkItem = nil
        isTrackingHorizontally = false
        pendingHorizontalDeltaX = 0
        pendingHorizontalDeltaY = 0
        lastEventTimestamp = nil
        velocitySamples.removeAll(keepingCapacity: true)
        lastIntentDirection = nil
    }

    private func recentVelocity() -> (x: CGFloat, y: CGFloat) {
        guard !velocitySamples.isEmpty else { return (0, 0) }
        let count = CGFloat(velocitySamples.count)
        return (
            velocitySamples.reduce(0) { $0 + $1.x } / count,
            velocitySamples.reduce(0) { $0 + $1.y } / count
        )
    }

    private func reportIntent(forLogicalVelocity value: CGFloat) {
        guard abs(value) > 0.0001 else { return }
        let direction: HorizontalWeekDirection = value > 0 ? .later : .earlier
        guard direction != lastIntentDirection else { return }
        lastIntentDirection = direction
        callbacks.onHorizontalIntent(direction)
    }

    private func reportBoundaryIfNeeded() {
        let anchor = Int(floor(logicalPosition))
        guard anchor != lastReportedAnchor else { return }
        lastReportedAnchor = anchor
        callbacks.onPositionChanged(logicalPosition)
    }

    private func applyHorizontalFrames(
        animated: Bool,
        completion: (() -> Void)? = nil
    ) {
        guard gridWidth > 0 else {
            completion?()
            return
        }
        let startPosition = presentedWeekPosition
        hourMarginAnimationTimer?.invalidate()
        hourMarginAnimationTimer = nil
        let updates = {
            for slot in 0..<3 {
                guard self.pages.indices.contains(slot) else { continue }
                let x = (CGFloat(self.pages[slot].logicalIndex)
                    - self.logicalPosition) * self.gridWidth
                self.headerHosts[slot].setFrameOrigin(NSPoint(x: x, y: 0))
                self.headerHosts[slot].setFrameSize(NSSize(
                    width: self.gridWidth,
                    height: self.headerClipView.bounds.height
                ))
                self.bodyHosts[slot].setFrameOrigin(NSPoint(x: x, y: 0))
                self.bodyHosts[slot].setFrameSize(NSSize(
                    width: self.gridWidth,
                    height: self.pages[slot].bodyHeight
                ))
                self.footerHosts[slot].setFrameOrigin(NSPoint(x: x, y: 0))
                self.footerHosts[slot].setFrameSize(NSSize(
                    width: self.gridWidth,
                    height: self.footerClipView.bounds.height
                ))
            }
        }

        guard animated else {
            updates()
            updateHourLabels()
            completion?()
            return
        }
        // Only the existing 0.20-second snap needs presentation sampling.
        // The background view is rebuilt only on crossing a day, not per frame.
        updateHourLabels(at: startPosition)
        let marginTimer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.updateHourLabels()
        }
        hourMarginAnimationTimer = marginTimer
        RunLoop.main.add(marginTimer, forMode: .common)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.20
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            for slot in 0..<3 where pages.indices.contains(slot) {
                let x = (CGFloat(pages[slot].logicalIndex) - logicalPosition)
                    * gridWidth
                headerHosts[slot].animator().setFrameOrigin(NSPoint(x: x, y: 0))
                bodyHosts[slot].animator().setFrameOrigin(NSPoint(x: x, y: 0))
                footerHosts[slot].animator().setFrameOrigin(NSPoint(x: x, y: 0))
            }
        } completionHandler: { [weak self] in
            marginTimer.invalidate()
            if let self, self.hourMarginAnimationTimer === marginTimer {
                self.hourMarginAnimationTimer = nil
                self.updateHourLabels()
            }
            completion?()
        }
    }

    private func makeHost() -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        // These bands already have explicit native frames, including the titlebar underlay.
        host.safeAreaRegions = []
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        return host
    }

    deinit {
        hourMarginAnimationTimer?.invalidate()
        finishWorkItem?.cancel()
        if let verticalObserver {
            NotificationCenter.default.removeObserver(verticalObserver)
        }
    }
}
#endif
