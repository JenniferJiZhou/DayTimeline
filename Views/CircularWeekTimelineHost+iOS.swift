#if os(iOS)
import SwiftUI
import UIKit

private final class CircularWeekHeaderClipView: UIView {
    var acceptsPoint: ((CGPoint) -> Bool)?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) && acceptsPoint?(point) != false
    }
}

struct PlatformCircularWeekTimelineHost: UIViewRepresentable {
    var pages: [CircularWeekPageBands]
    var initialPosition: CGFloat
    var verticalRequest: CircularWeekVerticalRequest?
    var contentVersion: Int
    var isSessionDragging: Bool = false
    var callbacks: CircularWeekTimelineCallbacks

    func makeUIView(context: Context) -> CircularWeekTimelineContainerView {
        let view = CircularWeekTimelineContainerView()
        view.callbacks = callbacks
        view.isSessionDragging = isSessionDragging
        view.setPages(pages, contentVersion: contentVersion)
        view.setExternalPosition(initialPosition)
        view.apply(verticalRequest)
        return view
    }

    func updateUIView(
        _ view: CircularWeekTimelineContainerView,
        context: Context
    ) {
        view.callbacks = callbacks
        view.isSessionDragging = isSessionDragging
        view.setPages(pages, contentVersion: contentVersion)
        view.setExternalPosition(initialPosition)
        view.apply(verticalRequest)
    }
}

final class CircularWeekTimelineContainerView: UIView,
    UIGestureRecognizerDelegate,
    UIScrollViewDelegate
{
    var callbacks = CircularWeekTimelineCallbacks.none
    var isSessionDragging = false {
        didSet { horizontalPan.isEnabled = !isSessionDragging }
    }

    private let headerClipView = CircularWeekHeaderClipView()
    private let bodyScrollView = UIScrollView()
    private let footerClipView = UIView()
    private var headerHosts: [UIHostingController<AnyView>] = []
    private var bodyHosts: [UIHostingController<AnyView>] = []
    private var footerHosts: [UIHostingController<AnyView>] = []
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
    private lazy var horizontalPan = UIPanGestureRecognizer(
        target: self,
        action: #selector(handleHorizontalPan(_:))
    )

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        headerClipView.clipsToBounds = true
        headerClipView.acceptsPoint = { [weak self] point in
            guard let self else { return false }
            for slot in self.pages.indices {
                let frame = self.headerHosts[slot].view.frame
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
        footerClipView.clipsToBounds = true
        bodyScrollView.clipsToBounds = true
        bodyScrollView.alwaysBounceVertical = true
        bodyScrollView.alwaysBounceHorizontal = false
        bodyScrollView.showsHorizontalScrollIndicator = false
        bodyScrollView.showsVerticalScrollIndicator = false
        bodyScrollView.isDirectionalLockEnabled = true
        bodyScrollView.contentInsetAdjustmentBehavior = .never
        bodyScrollView.delegate = self

        addSubview(bodyScrollView)
        addSubview(headerClipView)
        addSubview(footerClipView)

        for _ in 0..<3 {
            let header = makeHost()
            let body = makeHost()
            let footer = makeHost()
            headerClipView.addSubview(header.view)
            bodyScrollView.addSubview(body.view)
            footerClipView.addSubview(footer.view)
            headerHosts.append(header)
            bodyHosts.append(body)
            footerHosts.append(footer)
        }

        horizontalPan.delegate = self
        horizontalPan.cancelsTouchesInView = false
        addGestureRecognizer(horizontalPan)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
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
            visibleHeaderHeight: visiblePage?.headerHitHeights.max()
        )
        headerClipView.frame = CGRect(
            x: 0,
            y: 0,
            width: bounds.width,
            height: overlayLayout.headerHeight
        )
        footerClipView.frame = CGRect(
            x: 0,
            y: overlayLayout.footerOriginY,
            width: bounds.width,
            height: overlayLayout.footerHeight
        )
        bodyScrollView.frame = CGRect(
            x: 0,
            y: overlayLayout.bodyOriginY,
            width: bounds.width,
            height: overlayLayout.bodyHeight
        )
        // Room to scroll the first and last hour clear of the floating bands.
        bodyScrollView.contentInset = UIEdgeInsets(
            top: overlayLayout.bodyRevealTop,
            left: 0,
            bottom: overlayLayout.bodyRevealBottom,
            right: 0
        )
        let bodyHeight = pages.map(\.bodyHeight).max() ?? 0
        bodyScrollView.contentSize = CGSize(
            width: bounds.width,
            height: bodyHeight
        )
        applyHorizontalFrames()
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
        setNeedsLayout()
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
        setNeedsLayout()
    }

    func apply(_ request: CircularWeekVerticalRequest?) {
        guard let request,
              request.id != appliedVerticalRequestID else { return }
        appliedVerticalRequestID = request.id
        let maximum = max(
            bodyScrollView.contentSize.height - bodyScrollView.bounds.height
                + bodyScrollView.contentInset.bottom,
            0
        )
        let target = CGPoint(
            x: 0,
            y: min(max(request.offset, 0), maximum)
        )
        bodyScrollView.setContentOffset(target, animated: request.animated)
    }

    override func gestureRecognizerShouldBegin(
        _ gestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === horizontalPan,
              bounds.width > 0 else { return true }
        guard !isSessionDragging else { return false }
        let velocity = horizontalPan.velocity(in: self)
        return abs(velocity.x)
            >= abs(velocity.y) * CircularWeekCarouselPolicy.horizontalDominance
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        callbacks.onVerticalOffsetChanged(scrollView.contentOffset.y)
    }

    @objc
    private func handleHorizontalPan(_ recognizer: UIPanGestureRecognizer) {
        guard bounds.width > 0 else { return }
        switch recognizer.state {
        case .began:
            // This swipe takes over from a glide still in flight: it starts
            // from where the page is on screen, and that glide's completion
            // must not reset it or report its target.
            settleArbiter.interrupt()
            stopGlide()
            isTrackingHorizontally = true
            gestureStartPosition = logicalPosition
            lastIntentDirection = nil
            bodyScrollView.isScrollEnabled = false
            reportIntent(forLogicalVelocity: CircularWeekCarouselPolicy.logicalVelocity(
                physicalVelocityX: recognizer.velocity(in: self).x,
                viewportWidth: bounds.width
            ))

        case .changed:
            let translation = recognizer.translation(in: self)
            let newPosition = CircularWeekCarouselPolicy.logicalPosition(
                startPosition: gestureStartPosition,
                physicalTranslationX: translation.x,
                viewportWidth: bounds.width
            )
            let logicalDelta = newPosition - logicalPosition
            logicalPosition = newPosition
            reportIntent(forLogicalVelocity: logicalDelta)
            reportBoundaryIfNeeded()
            applyHorizontalFrames()

        case .ended:
            let velocity = recognizer.velocity(in: self)
            let normalizedX = CircularWeekCarouselPolicy.logicalVelocity(
                physicalVelocityX: velocity.x,
                viewportWidth: bounds.width
            )
            let normalizedY = velocity.y / bounds.width
            finishHorizontalInteraction(
                velocityX: normalizedX,
                velocityY: normalizedY
            )

        case .cancelled, .failed:
            _ = settleArbiter.takeInterruptedTarget()
            bodyScrollView.isScrollEnabled = true
            isTrackingHorizontally = false
            callbacks.onPositionChanged(logicalPosition)
            callbacks.onSettled(logicalPosition)

        default:
            break
        }
    }

    private func finishHorizontalInteraction(
        velocityX: CGFloat,
        velocityY: CGFloat
    ) {
        let decision = CircularWeekCarouselPolicy.release(
            position: logicalPosition,
            startPosition: gestureStartPosition,
            velocityX: velocityX,
            velocityY: velocityY,
            direction: lastIntentDirection
        )
        bodyScrollView.isScrollEnabled = true
        let target = CircularWeekCarouselPolicy.releaseTarget(
            decision,
            startPosition: gestureStartPosition,
            interruptedTarget: settleArbiter.takeInterruptedTarget()
        )
        settleHorizontalPosition(target, velocity: velocityX)
    }

    /// Glides from the current position to `targetPosition`, starting at the
    /// release speed and slowing into place.
    private func settleHorizontalPosition(_ targetPosition: CGFloat, velocity: CGFloat) {
        stopGlide()
        glideToken = settleArbiter.begin(target: targetPosition)
        glide = CircularWeekGlide(from: logicalPosition, to: targetPosition, velocity: velocity)
        glideStart = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(stepGlide(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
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
        let finished = force || glide.isFinished(at: elapsed, viewportWidth: bounds.width)
        logicalPosition = finished ? glide.target : glide.position(at: elapsed)
        reportBoundaryIfNeeded()
        applyHorizontalFrames()
        guard finished else { return }
        stopGlide()
        // The week now on screen sets the room above its first hour.
        setNeedsLayout()
        guard settleArbiter.finish(glideToken) else { return }
        isTrackingHorizontally = false
        lastReportedAnchor = Int(floor(glide.target))
        callbacks.onPositionChanged(glide.target)
        callbacks.onSettled(glide.target)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil, glide != nil { advanceGlide(force: true) }
    }

    private func stopGlide() {
        glideLink?.invalidate()
        glideLink = nil
        glide = nil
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

    private func applyHorizontalFrames() {
        guard bounds.width > 0 else { return }
        for slot in 0..<3 {
            guard pages.indices.contains(slot) else { continue }
            let x = (CGFloat(pages[slot].logicalIndex) - logicalPosition) * bounds.width
            headerHosts[slot].view.frame = CGRect(
                x: x,
                y: 0,
                width: bounds.width,
                height: headerClipView.bounds.height
            )
            bodyHosts[slot].view.frame = CGRect(
                x: x,
                y: 0,
                width: bounds.width,
                height: pages[slot].bodyHeight
            )
            footerHosts[slot].view.frame = CGRect(
                x: x,
                y: 0,
                width: bounds.width,
                height: footerClipView.bounds.height
            )
        }
    }

    private func makeHost() -> UIHostingController<AnyView> {
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        host.view.backgroundColor = .clear
        return host
    }
}
#endif
