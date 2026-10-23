#if os(macOS)
import AppKit
import QuartzCore
import SwiftUI

struct MacTimelineHourLabels: NSViewRepresentable {
    var day: Date
    var calendar: Calendar
    var hourHeight: CGFloat
    var background: AppBackgroundChoice
    var temporalBackground: TimelineTemporalBackgroundChoice

    func makeNSView(context: Context) -> MacTimelineHourLabelsView {
        MacTimelineHourLabelsView()
    }

    func updateNSView(_ view: MacTimelineHourLabelsView, context: Context) {
        view.configure(day: day, calendar: calendar, hourHeight: hourHeight,
                       background: background, temporalBackground: temporalBackground)
    }
}

struct MacWeekHourLabelConfiguration: Equatable {
    var weekZeroStart: Date
    var calendar: Calendar
    var background: AppBackgroundChoice
    var temporalBackground: TimelineTemporalBackgroundChoice
}

/// Guides share the container's fixed session endpoint at the number margin.
/// Their page geometry remains full-width for continuous horizontal paging.
struct MacWeekHourGuideLines: NSViewRepresentable {
    var day: Date
    var calendar: Calendar
    var currentTime: Date
    var hourHeight: CGFloat
    var background: AppBackgroundChoice
    var temporalBackground: TimelineTemporalBackgroundChoice

    func makeNSView(context: Context) -> MacWeekHourGuideLinesView { MacWeekHourGuideLinesView() }
    func updateNSView(_ view: MacWeekHourGuideLinesView, context: Context) {
        view.configure(day: day, calendar: calendar, currentTime: currentTime, hourHeight: hourHeight,
            background: background, temporalBackground: temporalBackground)
    }
}

final class MacWeekHourGuideLinesView: NSView {
    private struct Configuration: Equatable {
        var day: Date
        var calendar: Calendar
        var currentTime: Date
        var hourHeight: CGFloat
        var background: AppBackgroundChoice
        var temporalBackground: TimelineTemporalBackgroundChoice
    }
    private var configuration: Configuration?
    private let guides = (0...24).map { _ in CALayer() }
    private let guideMask = CALayer()
    private weak var calendarContainer: CircularWeekTimelineContainerView?
    private var lastGuideSize: CGSize?
    private var lastHourHeight: CGFloat?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        guideMask.backgroundColor = NSColor.black.cgColor
        layer?.mask = guideMask
        for (hour, guide) in guides.enumerated() {
            guide.opacity = hour == 0 || hour == 24 ? 0.3 : 0.12
            layer?.addSublayer(guide)
        }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(day: Date, calendar: Calendar, currentTime: Date, hourHeight: CGFloat,
                   background: AppBackgroundChoice, temporalBackground: TimelineTemporalBackgroundChoice) {
        let value = Configuration(day: day, calendar: calendar, currentTime: currentTime,
            hourHeight: hourHeight, background: background, temporalBackground: temporalBackground)
        guard value != configuration else { return }
        configuration = value
        updateFrames()
        refreshColors()
    }

    override func layout() {
        super.layout()
        connectToCalendar()
        updateFrames()
    }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        connectToCalendar()
        updateFrames()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        connectToCalendar()
        updateFrames()
        refreshColors()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func connectToCalendar() {
        var ancestor = superview
        while let view = ancestor, !(view is CircularWeekTimelineContainerView) { ancestor = view.superview }
        let container = ancestor as? CircularWeekTimelineContainerView
        guard container !== calendarContainer else { return }
        calendarContainer?.unregisterHourGuides(self)
        calendarContainer = container
        container?.registerHourGuides(self)
    }

    private func updateFrames() {
        let hourHeight = configuration?.hourHeight ?? 56
        if lastGuideSize != bounds.size || lastHourHeight != hourHeight {
            lastGuideSize = bounds.size
            lastHourHeight = hourHeight
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (hour, guide) in guides.enumerated() {
                guide.frame = CGRect(x: 0, y: CGFloat(hour) * hourHeight,
                    width: bounds.width, height: hour == 0 || hour == 24 ? 1.25 : 0.75)
            }
            CATransaction.commit()
        }
        updateCalendarClip()
    }

    func updateCalendarClip() {
        var width = bounds.width
        if let container = calendarContainer, container.hourLabelConfiguration != nil {
            width = TimelineHourLabelLayout.visibleGuideWidth(
                columnFrame: convert(bounds, to: container), calendarWidth: container.bounds.width)
        }
        let frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        guard guideMask.frame != frame else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        guideMask.frame = frame
        CATransaction.commit()
    }

    private func refreshColors() {
        guard let value = configuration else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (hour, guide) in guides.enumerated() {
                let moment = value.calendar.date(byAdding: .hour, value: hour,
                    to: value.calendar.startOfDay(for: value.day)) ?? value.day
                let foreground = CalendarBackgroundPolicy.foregroundRGB(at: moment,
                    comparedTo: value.currentTime, selectedBackground: value.background,
                    temporalBackground: value.temporalBackground)?.color ?? Color.secondary
                guide.backgroundColor = NSColor(foreground).cgColor
            }
            CATransaction.commit()
        }
    }
}

/// Decorative numbers only: no background, tracking areas, hit targets or
/// per-pointer work. A layer translation keeps Week labels on the native grid
/// without publishing scroll offsets through SwiftUI.
final class MacTimelineHourLabelsView: NSView {
    private let numbers = CALayer()
    private let labels = (0..<24).map { _ in CATextLayer() }
    private let digitFont = NSFont(name: AppTypography.fontName(for: .number),
                                  size: AppTypography.adjustedPointSize(10, for: .number))
        ?? .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private var day: Date?
    private var calendar = Calendar.current
    private var hourHeight: CGFloat = 56
    private var background = AppBackgroundChoice.system
    private var temporalBackground = TimelineTemporalBackgroundChoice.off
    private var verticalOffset: CGFloat = 0
    private var lastFrameLayout: CGSize?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(numbers)
        for (hour, label) in labels.enumerated() {
            label.string = TimelineHourLabelLayout.text(for: hour)
            label.font = digitFont
            label.fontSize = digitFont.pointSize
            label.alignmentMode = .left
            label.opacity = 0.68
            numbers.addSublayer(label)
        }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    func configure(day: Date, calendar: Calendar, hourHeight: CGFloat,
                   background: AppBackgroundChoice, temporalBackground: TimelineTemporalBackgroundChoice) {
        guard self.day != day || self.calendar != calendar || self.hourHeight != hourHeight
                || self.background != background || self.temporalBackground != temporalBackground else { return }
        self.day = day
        self.calendar = calendar
        self.hourHeight = hourHeight
        self.background = background
        self.temporalBackground = temporalBackground
        updateFrames()
        refreshColors()
    }

    func setVerticalOffset(_ offset: CGFloat) {
        guard offset.isFinite, abs(verticalOffset - offset) > 0.001 else { return }
        verticalOffset = offset
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        numbers.position = CGPoint(x: 0, y: -offset)
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        updateFrames()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateBackingScale()
        refreshColors()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        updateFrames()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBackingScale()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func updateBackingScale() {
        for label in labels { label.contentsScale = window?.backingScaleFactor ?? 2 }
    }

    private func updateFrames() {
        // Stay at the calendar's actual margin. Pinning to a narrow Compare
        // viewport would put digits over event columns that continue offscreen.
        let rightEdge = bounds.maxX
        let frameLayout = CGSize(width: rightEdge, height: hourHeight)
        guard lastFrameLayout != frameLayout else { return }
        lastFrameLayout = frameLayout
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        numbers.anchorPoint = .zero
        numbers.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: 24 * hourHeight + 21)
        numbers.position = CGPoint(x: 0, y: -verticalOffset)
        for (hour, label) in labels.enumerated() {
            if let frame = TimelineHourLabelLayout.frame(for: hour, width: rightEdge, hourHeight: hourHeight) {
                label.frame = frame
                label.isHidden = false
            } else {
                label.isHidden = true
            }
        }
        CATransaction.commit()
    }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            // Keep the same color source as the current-time stroke. Layer
            // opacity, not a separate color, keeps these numbers unobtrusive.
            let ink = NSColor(ContinuousNowIndicator.orange)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: digitFont, .foregroundColor: ink, .strokeColor: ink,
                // Negative stroke width retains the fill and adds a light
                // outline without replacing Herculanum or increasing its size.
                .strokeWidth: -1.5
            ]
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (hour, label) in labels.enumerated() {
                label.foregroundColor = ink.cgColor
                label.string = NSAttributedString(string: TimelineHourLabelLayout.text(for: hour)!,
                                                   attributes: attributes)
            }
            CATransaction.commit()
        }
    }
}
#endif
