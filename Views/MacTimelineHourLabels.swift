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
