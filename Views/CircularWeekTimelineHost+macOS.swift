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

private struct CircularWeekHourMarginHeader: View {
    var configuration: MacWeekHourLabelConfiguration
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let choice = CalendarBackgroundPolicy.effectiveBackground(
            selectedBackground: configuration.background,
            temporalBackground: configuration.temporalBackground,
            systemColorScheme: colorScheme
        )
        switch choice.calendarHeaderSurfaceStyle {
        case .systemSecondary:
            Color.clear
        case let .solid(rgb):
            rgb.color.opacity(CalendarBackgroundPolicy.headerOpacity(reduceTransparency: reduceTransparency))
        }
    }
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
    var interactiveContentWidth: CGFloat?
    private var isRoutingPhasedHorizontalGesture = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if bounds.contains(local), let width = interactiveContentWidth, local.x >= width {
            // Layer masks do not trim AppKit hit testing. Keep this area
            // scrollable without activating a clipped block or creation target.
            return self
        }
        return super.hitTest(point)
    }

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
        // Numbers float over the same seven-day canvas instead of reserving a
        // separate column. Keep page stride and visible width identical so a
        // week boundary cannot expose an unrendered sliver beyond the buffer.
        TimelineHourLabelLayout.gridWidth(in: bounds.width, reservingHourLabels: false)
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
    private let hourGuideViews = NSHashTable<MacWeekHourGuideLinesView>.weakObjects()
    private let hourMarginClipView = CircularWeekHourMarginView()
    private let hourMarginBackground = NSHostingView(rootView: AnyView(EmptyView()))
    private let hourMarginHeaderClipView = CircularWeekHourMarginView()
    private let hourMarginHeader = NSHostingView(rootView: AnyView(EmptyView()))
    private var appliedHourMarginDay: Date?
    private var appliedHourMarginConfiguration: MacWeekHourLabelConfiguration?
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
    private var settleArbiter = CircularWeekSettleArbiter()
    private var glide: CircularWeekGlide?
    private var glideStart: CFTimeInterval = 0
    private var glideToken = 0
    private var glideLink: CADisplayLink?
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
        hourMarginHeaderClipView.identifier = NSUserInterfaceItemIdentifier("timelineHourMarginHeader")
        hourMarginHeaderClipView.wantsLayer = true
        hourMarginHeaderClipView.layer?.masksToBounds = true
        hourMarginHeader.safeAreaRegions = []
        hourMarginHeaderClipView.addSubview(hourMarginHeader)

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

        addSubview(hourMarginClipView)
        addSubview(bodyScrollView)
        addSubview(hourMarginHeaderClipView)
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
        let visiblePage = pages.min { abs(CGFloat($0.logicalIndex) - logicalPosition) < abs(CGFloat($1.logicalIndex) - logicalPosition) }
        let overlayLayout = CircularWeekOverlayLayoutPolicy.layout(
            containerHeight: bounds.height,
            headerHeight: headerHeight,
            headerSurfaceHeight: headerSurfaceHeight,
            footerHeight: footerHeight,
            topOverlayInset: topOverlayInset,
            visibleHeaderHeight: visiblePage?.headerHitHeights.max()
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
            width: bounds.width,
            height: overlayLayout.bodyHeight
        )
        let hourLabelTop = max(bodyScrollView.frame.minY, overlayLayout.headerOriginY + headerSurfaceHeight)
        // Keep the digits pinned and the background continuous. Sessions stop
        // at the guide endpoint, while paging still uses the full canvas.
        let hourLabelX = hourLabelConfiguration == nil ? bounds.width
            : max(0, bounds.width - TimelineHourLabelLayout.gutterWidth)
        hourLabels.frame = CGRect(x: hourLabelX, y: hourLabelTop,
            width: max(0, bounds.width - hourLabelX), height: max(0, bodyScrollView.frame.maxY - hourLabelTop))
        bodyScrollView.interactiveContentWidth = hourLabelX
        let edgeTrim = outerEdgeTrim
        let marginTop = topOverlayInset == nil ? hourLabels.frame.minY : bodyScrollView.frame.minY
        hourMarginClipView.frame = CGRect(x: hourLabelX - edgeTrim, y: marginTop,
            width: hourLabels.frame.width + edgeTrim, height: max(0, bodyScrollView.frame.maxY - marginTop))
        // Native/month chrome already spans the full window. Fill only the
        // weekday strip here, so its translucency is never applied twice.
        hourMarginHeaderClipView.frame = CGRect(x: hourLabelX - edgeTrim,
            y: overlayLayout.headerOriginY, width: hourLabels.frame.width + edgeTrim,
            height: max(0, headerSurfaceHeight))
        hourMarginHeader.frame = hourMarginHeaderClipView.bounds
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
            width: bounds.width,
            height: bodyHeight
        )
        // Match the body/session edge to the guides, without narrowing page
        // geometry. The full-width header must still cover the outer seam.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (view, edgeMask) in zip([headerClipView, bodyScrollView, footerClipView], outerEdgeMasks) {
            let trim = view === bodyScrollView ? bounds.width - hourLabelX
                : (view === footerClipView ? edgeTrim : 0)
            edgeMask.frame = CGRect(x: 0, y: 0, width: max(0, view.bounds.width - trim),
                                    height: view.bounds.height)
        }
        CATransaction.commit()
        // The chrome inset and the room for the floating header rows share one
        // top inset; the footer gets matching room at the bottom.
        bodyScrollView.contentInsets.bottom = overlayLayout.bodyRevealBottom
        let newInset = (topOverlayInset.map { max($0, 0) + max(headerSurfaceHeight, 0) } ?? 0)
            + overlayLayout.bodyRevealTop
        if abs(newInset - bodyHeaderInset) > 0.5 {
            let logicalOffset = bodyScrollView.contentView.bounds.origin.y + bodyHeaderInset
            bodyHeaderInset = newInset
            bodyScrollView.contentInsets.top = newInset
            let offset = CalendarChromeLayoutPolicy.scrollOffset(for: logicalOffset, topInset: newInset,
                documentHeight: bodyHeight, viewportHeight: bodyScrollView.contentSize.height)
            bodyScrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
            bodyScrollView.reflectScrolledClipView(bodyScrollView.contentView)
        }
        applyHorizontalFrames()
        if let request = pendingVerticalRequest {
            pendingVerticalRequest = nil
            applyLaidOutVerticalRequest(request)
        }
    }

    private func updateHourLabels() {
        let position = logicalPosition
        guard let configuration = hourLabelConfiguration,
              let dayOffset = TimelineHourLabelLayout.rightmostDayOffset(at: Double(position),
                trailingInset: Double(min(TimelineHourLabelLayout.gutterWidth, gridWidth)),
                viewportWidth: Double(gridWidth)),
              let day = configuration.calendar.date(byAdding: .day, value: dayOffset,
                                                     to: configuration.weekZeroStart) else {
            hourLabels.isHidden = true
            hourMarginClipView.isHidden = true
            hourMarginHeaderClipView.isHidden = true
            return
        }
        hourLabels.isHidden = false
        hourMarginClipView.isHidden = false
        // The weekday band now spans the full canvas too. Its former margin
        // filler must stay hidden or the last 22 points would be tinted twice.
        hourMarginHeaderClipView.isHidden = true
        hourLabels.configure(day: day, calendar: configuration.calendar, hourHeight: 56,
            background: configuration.background, temporalBackground: configuration.temporalBackground)
        if appliedHourMarginDay != day || appliedHourMarginConfiguration != configuration {
            appliedHourMarginDay = day
            appliedHourMarginConfiguration = configuration
            hourMarginHeader.rootView = AnyView(CircularWeekHourMarginHeader(configuration: configuration))
            let choice = configuration.background == .system ? configuration.temporalBackground : .off
            hourMarginBackground.rootView = AnyView(TimelineView(.periodic(from: .now, by: 60)) { context in
                ZStack {
                    if let rgb = configuration.background.rgb { rgb.color }
                    TimelineTemporalBackgroundLayer(choice: choice,
                        pastFraction: TimelineTemporalBackgroundPolicy.pastFraction(
                            for: day, comparedTo: context.date, calendar: configuration.calendar),
                        height: 24 * 56)
                }.frame(height: 24 * 56)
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
        let marginOffset = bodyScrollView.contentView.bounds.origin.y
            + hourMarginClipView.frame.minY - bodyScrollView.frame.minY
        let origin = CGPoint(x: 0, y: -marginOffset)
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

        let sourceSlots = CircularWeekSlotAssignment.sourceSlots(
            previous: oldPages.map(\.logicalIndex),
            next: pages.map(\.logicalIndex)
        )
        let reorderedHeaderHosts = sourceSlots.map { oldHeaderHosts[$0] }
        let reorderedBodyHosts = sourceSlots.map { oldBodyHosts[$0] }
        let reorderedFooterHosts = sourceSlots.map { oldFooterHosts[$0] }
        let reorderedKeys = sourceSlots.map { oldHostKeys[$0] }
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
        // A snap in flight owns the position until it reports where it landed.
        guard !isTrackingHorizontally, !settleArbiter.isSettling,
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
            // This swipe takes over from a glide still in flight: it starts
            // from where the page is on screen, and that glide's completion
            // must not reset it or report its target.
            settleArbiter.interrupt()
            stopGlide()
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
        applyHorizontalFrames()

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

        let target = CircularWeekCarouselPolicy.releaseTarget(
            decision,
            startPosition: gestureStartPosition,
            interruptedTarget: settleArbiter.takeInterruptedTarget()
        )
        settleHorizontalPosition(target, velocity: recent.x)
    }

    /// Glides from the current position to `targetPosition`, starting at the
    /// release speed and slowing into place.
    private func settleHorizontalPosition(_ targetPosition: CGFloat, velocity: CGFloat) {
        stopGlide()
        glideToken = settleArbiter.begin(target: targetPosition)
        glide = CircularWeekGlide(from: logicalPosition, to: targetPosition, velocity: velocity)
        glideStart = CACurrentMediaTime()
        let link = displayLink(target: self, selector: #selector(stepGlide(_:)))
        link.add(to: .main, forMode: .common)
        glideLink = link
        stepGlide(link)
    }

    @objc
    private func stepGlide(_ link: CADisplayLink) {
        advanceGlide(force: false)
    }

    /// Moves the glide to the current frame, or straight to its target when
    /// `force` is set (the view left its window, so no more frames arrive).
    private func advanceGlide(force: Bool) {
        guard let glide else { return stopGlide() }
        let elapsed = CACurrentMediaTime() - glideStart
        let finished = force || glide.isFinished(at: elapsed, viewportWidth: gridWidth)
        logicalPosition = finished ? glide.target : glide.position(at: elapsed)
        reportBoundaryIfNeeded()
        applyHorizontalFrames()
        guard finished else { return }
        stopGlide()
        // The week now on screen sets the room above its first hour.
        needsLayout = true
        guard settleArbiter.finish(glideToken) else { return }
        resetHorizontalTracking()
        lastReportedAnchor = Int(floor(glide.target))
        callbacks.onPositionChanged(glide.target)
        callbacks.onSettled(glide.target)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil, glide != nil { advanceGlide(force: true) }
    }

    private func stopGlide() {
        glideLink?.invalidate()
        glideLink = nil
        glide = nil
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

    /// Places the three pages for the current position. The release glide
    /// calls this every frame, so the hour labels follow the page directly.
    private func applyHorizontalFrames() {
        guard gridWidth > 0 else { return }
        for slot in 0..<3 {
            guard pages.indices.contains(slot) else { continue }
            let x = (CGFloat(pages[slot].logicalIndex) - logicalPosition) * gridWidth
            headerHosts[slot].setFrameOrigin(NSPoint(x: x, y: 0))
            headerHosts[slot].setFrameSize(NSSize(width: gridWidth, height: headerClipView.bounds.height))
            bodyHosts[slot].setFrameOrigin(NSPoint(x: x, y: 0))
            bodyHosts[slot].setFrameSize(NSSize(width: gridWidth, height: pages[slot].bodyHeight))
            footerHosts[slot].setFrameOrigin(NSPoint(x: x, y: 0))
            footerHosts[slot].setFrameSize(NSSize(width: gridWidth, height: footerClipView.bounds.height))
        }
        for guides in hourGuideViews.allObjects { guides.updateCalendarClip() }
        updateHourLabels()
    }

    func registerHourGuides(_ view: MacWeekHourGuideLinesView) {
        hourGuideViews.add(view)
        view.updateCalendarClip()
    }

    func unregisterHourGuides(_ view: MacWeekHourGuideLinesView) {
        hourGuideViews.remove(view)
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
        glideLink?.invalidate()
        finishWorkItem?.cancel()
        if let verticalObserver {
            NotificationCenter.default.removeObserver(verticalObserver)
        }
    }
}
#endif
