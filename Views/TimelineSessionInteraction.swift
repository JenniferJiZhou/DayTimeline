import Observation
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

@MainActor @Observable
final class TimelineSessionInteraction {
    struct Preview: Equatable {
        var day: Date
        var start: Date
        var end: Date
        var target: TimelineSessionReference?
        var isLink: Bool
    }
    struct Reassignment {
        var ids: [UUID]
        var plan: ScheduledPlanLink
    }
    static let dragType = UTType(exportedAs: "com.daytimeline.calendar-session", conformingTo: .data)
    let store: CalendarStore
    var source: TimelineSessionReference?
    var preview: Preview?
    var dragToken = UUID()
    var isActivelyDragging = false
    var grabOffset: TimeInterval = 0
    var preparedGrabOffset: TimeInterval = 0
    var preparedSourceID: String?
    var pendingReassignment: Reassignment?
    var error: String?
    var notice: String?
    @ObservationIgnored private var undoAction: (() throws -> Void)?
    @ObservationIgnored private var noticeToken = UUID()

    init(store: CalendarStore) { self.store = store }

    func begin(_ reference: TimelineSessionReference) -> NSItemProvider {
        source = reference
        isActivelyDragging = true
        preview = nil
        grabOffset = preparedSourceID == reference.id ? preparedGrabOffset : 0
        dragToken = UUID()
        let tokenData = Data(dragToken.uuidString.utf8)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: Self.dragType.identifier, visibility: .ownProcess) { completion in
            completion(tokenData, nil)
            return nil
        }
        return provider
    }

    func finishDrag() { source = nil; preview = nil; isActivelyDragging = false }
    func finishDrag(token: UUID) { if dragToken == token { finishDrag() } }

    func link(for reference: TimelineSessionReference) throws -> ScheduledPlanLink {
        guard reference.kind == .plan, let event = store.scheduledEvent(id: reference.sourceID) else { throw TimelineSessionInteractionError.missingRecord }
        return ScheduledPlanLink(event: event, start: reference.start, end: reference.end)
    }

    func commitDrop(source: TimelineSessionReference, target: TimelineSessionReference?, start: Date) {
        do {
            if let target, target.kind != source.kind {
                let plan = try link(for: source.kind == .plan ? source : target)
                let actual = source.kind == .actual ? source : target
                do {
                    let receipt = try store.associateActualSessions([actual.sourceID], with: plan)
                    publishAssociation(receipt)
                } catch TimelineSessionInteractionError.alreadyLinked {
                    pendingReassignment = .init(ids: [actual.sourceID], plan: plan)
                }
            } else {
                let receipt = try store.moveTimelineSession(source, to: start)
                guard receipt.moved != source else { return }
                publishUndo("Session moved") { try self.store.undoTimelineMove(receipt) }
            }
        } catch { self.error = error.localizedDescription }
    }

    func confirmReassignment() {
        guard let pending = pendingReassignment else { return }
        pendingReassignment = nil
        do { publishAssociation(try store.associateActualSessions(pending.ids, with: pending.plan, allowReassignment: true)) }
        catch { self.error = error.localizedDescription }
    }

    func publishAssociation(_ receipt: TimelineAssociationReceipt) {
        guard !receipt.changes.isEmpty else { return }
        publishUndo("Plan link updated") { try self.store.undoActualAssociation(receipt) }
    }

    func publishUndo(_ title: String, action: @escaping () throws -> Void) {
        notice = title
        undoAction = action
        noticeToken = UUID()
        let token = noticeToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.noticeToken == token else { return }
            self.notice = nil; self.undoAction = nil
        }
    }

    func undo() {
        do { try undoAction?(); notice = nil; undoAction = nil }
        catch { self.error = error.localizedDescription }
    }
}

private struct TimelineSessionFeedback: ViewModifier {
    @Bindable var interaction: TimelineSessionInteraction
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let notice = interaction.notice {
                    HStack {
                        Text(notice)
                        Button("Undo") { interaction.undo() }.buttonStyle(.bordered)
                    }
                    .padding(10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 66)
                }
            }
            .alert("Could Not Update Session", isPresented: Binding(get: { interaction.error != nil }, set: { if !$0 { interaction.error = nil } })) {
                Button("OK", role: .cancel) { interaction.error = nil }
            } message: { Text(interaction.error ?? "") }
            .confirmationDialog("Replace the existing plan link?", isPresented: Binding(get: { interaction.pendingReassignment != nil }, set: { if !$0 { interaction.pendingReassignment = nil } }), titleVisibility: .visible) {
                Button("Replace Link") { interaction.confirmReassignment() }
                Button("Cancel", role: .cancel) { interaction.pendingReassignment = nil }
            } message: { Text("This Actual is already linked to another plan. Its original time and details will be kept.") }
    }
}

extension View {
    func timelineSessionFeedback(_ interaction: TimelineSessionInteraction) -> some View { modifier(TimelineSessionFeedback(interaction: interaction)) }

    func timelineSessionDrag(_ reference: TimelineSessionReference?, interaction: TimelineSessionInteraction, day: Date, originY: CGFloat, visibleStart: Date, hourHeight: CGFloat, calendar: Calendar, isEnabled: Bool = true, onTap: (() -> Void)? = nil) -> some View {
        modifier(TimelineSessionDragModifier(reference: reference, interaction: interaction, day: day, originY: originY, visibleStart: visibleStart, hourHeight: hourHeight, calendar: calendar, isEnabled: isEnabled, onTap: onTap))
    }

    #if os(macOS)
    /// Drag, drop and tap for every session in one day column, through a
    /// single native view and a single drop target. Giving each session its
    /// own native view and drop target made weeks with many sessions slow to
    /// draw. Apply it to the column, in the coordinate space of `targets`.
    /// macOS only: on iOS 17 a column-wide platform view can swallow taps on
    /// empty time, and its default lift preview would be the whole column.
    func timelineSessionDragLayer(_ targets: [TimelineSessionTarget], interaction: TimelineSessionInteraction, day: Date, hourHeight: CGFloat, calendar: Calendar, isEnabled: Bool = true, onTap: @escaping (TimelineSessionReference) -> Void) -> some View {
        modifier(TimelineSessionDragLayerModifier(targets: targets, interaction: interaction, day: day, hourHeight: hourHeight, calendar: calendar, isEnabled: isEnabled, onTap: onTap))
    }
    #endif

    func timelineSessionDrop(interaction: TimelineSessionInteraction, day: Date, hourHeight: CGFloat, calendar: Calendar, originY: CGFloat = 0) -> some View {
        onDrop(of: [TimelineSessionInteraction.dragType], delegate: TimelineSessionDropDelegate(interaction: interaction, day: day, originY: originY, hourHeight: hourHeight, calendar: calendar, target: { _ in nil }, owns: { $0 == nil }))
    }
}

private struct TimelineSessionDragModifier: ViewModifier {
    var reference: TimelineSessionReference?
    var interaction: TimelineSessionInteraction
    var day: Date
    var originY: CGFloat
    var visibleStart: Date
    var hourHeight: CGFloat
    var calendar: Calendar
    var isEnabled: Bool
    var onTap: (() -> Void)?

    @ViewBuilder func body(content: Content) -> some View {
        if isEnabled, let reference {
            content
                .contentShape(Rectangle())
                .overlay {
                    TimelineNativeDragSource(interaction: interaction, targets: [], fallback: reference, hourHeight: hourHeight, onPrepare: { _, location in
                        interaction.preparedSourceID = reference.id
                        interaction.preparedGrabOffset = max(0, visibleStart.timeIntervalSince(reference.start)) + max(0, location.y) / max(hourHeight, 1) * 3600
                    }, onTap: { _ in onTap?() })
                    .accessibilityHidden(true)
                }
                .onDrop(of: [TimelineSessionInteraction.dragType], delegate: TimelineSessionDropDelegate(interaction: interaction, day: day, originY: originY, hourHeight: hourHeight, calendar: calendar, target: { _ in reference }, owns: { $0?.id == reference.id }))
                .overlay {
                    if interaction.preview?.target?.id == reference.id {
                        TimelineSessionTargetHighlight(isLink: interaction.preview?.isLink == true)
                    }
                }
                .accessibilityHint("Drag to move; drop onto a different session type to link")
        } else { content }
    }
}

#if os(macOS)
private struct TimelineSessionDragLayerModifier: ViewModifier {
    var targets: [TimelineSessionTarget]
    var interaction: TimelineSessionInteraction
    var day: Date
    var hourHeight: CGFloat
    var calendar: Calendar
    var isEnabled: Bool
    var onTap: (TimelineSessionReference) -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if isEnabled {
            let targets = targets
            content
                .overlay {
                    TimelineNativeDragSource(interaction: interaction, targets: targets, fallback: nil, hourHeight: hourHeight, onPrepare: { target, location in
                        interaction.preparedSourceID = target.reference.id
                        interaction.preparedGrabOffset = max(0, target.visibleStart.timeIntervalSince(target.reference.start)) + max(0, location.y) / max(hourHeight, 1) * 3600
                    }, onTap: { target in onTap(target.reference) })
                    .accessibilityHidden(true)
                }
                .onDrop(of: [TimelineSessionInteraction.dragType], delegate: TimelineSessionDropDelegate(interaction: interaction, day: day, originY: 0, hourHeight: hourHeight, calendar: calendar, target: { TimelineSessionTargetLookup.target(at: $0, in: targets)?.reference }, owns: { reference in reference.map { reference in targets.contains { $0.reference.id == reference.id } } ?? true }))
        } else {
            content.timelineSessionDrop(interaction: interaction, day: day, hourHeight: hourHeight, calendar: calendar)
        }
    }
}
#endif

private struct TimelineSessionTargetHighlight: View {
    var isLink: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .stroke(isLink ? Color.blue : Color.orange, lineWidth: 3)
            .allowsHitTesting(false)
    }
}

#if os(macOS)
/// Outlines the session a drag is over, for a column using
/// timelineSessionDragLayer. Only this view reads the drag preview, so moving
/// a drag does not re-evaluate every session block. Place it in the column
/// after the blocks and before the drag label and now line.
struct TimelineSessionLayerHighlight: View {
    var interaction: TimelineSessionInteraction
    var targets: [TimelineSessionTarget]
    @ViewBuilder var body: some View {
        if let preview = interaction.preview, let targetID = preview.target?.id,
           let target = targets.last(where: { $0.reference.id == targetID }) {
            TimelineSessionTargetHighlight(isLink: preview.isLink)
                .frame(width: target.frame.width, height: target.frame.height)
                .offset(x: target.frame.minX, y: target.frame.minY)
        }
    }
}
#endif

// Native source callbacks guarantee cleanup even if a drag never enters a drop target.
// With `fallback` set, the whole view is one session; otherwise only the
// target frames take events and the rest passes through to the views below.
#if os(macOS)
private struct TimelineNativeDragSource: NSViewRepresentable {
    var interaction: TimelineSessionInteraction
    var targets: [TimelineSessionTarget]
    var fallback: TimelineSessionReference?
    var hourHeight: CGFloat
    var onPrepare: (TimelineSessionTarget, CGPoint) -> Void
    var onTap: (TimelineSessionTarget) -> Void
    func makeNSView(context: Context) -> SourceView { SourceView() }
    func updateNSView(_ view: SourceView, context: Context) { view.configuration = self }

    final class SourceView: NSView, NSDraggingSource {
        var configuration: TimelineNativeDragSource?
        private var downPoint: CGPoint?
        private var downTarget: TimelineSessionTarget?
        private var activeToken: UUID?
        private var hasDragged = false
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let configuration, configuration.fallback == nil else { return super.hitTest(point) }
            let local = convert(point, from: superview)
            return TimelineSessionTargetLookup.target(at: local, in: configuration.targets) == nil ? nil : self
        }
        private func target(at point: CGPoint) -> (TimelineSessionTarget, CGPoint)? {
            guard let configuration else { return nil }
            if let fallback = configuration.fallback {
                return (TimelineSessionTarget(reference: fallback, frame: bounds, visibleStart: fallback.start), point)
            }
            guard let target = TimelineSessionTargetLookup.target(at: point, in: configuration.targets) else { return nil }
            return (target, CGPoint(x: point.x - target.frame.minX, y: point.y - target.frame.minY))
        }
        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            downPoint = point
            downTarget = target(at: point)?.0
            activeToken = nil
            hasDragged = false
        }
        override func mouseDragged(with event: NSEvent) {
            guard let configuration, let downPoint, let downTarget, activeToken == nil else { return }
            let point = convert(event.locationInWindow, from: nil)
            guard hypot(point.x - downPoint.x, point.y - downPoint.y) >= 5 else { return }
            configuration.onPrepare(downTarget, CGPoint(x: downPoint.x - downTarget.frame.minX, y: downPoint.y - downTarget.frame.minY))
            _ = configuration.interaction.begin(downTarget.reference)
            let token = configuration.interaction.dragToken
            activeToken = token
            hasDragged = true
            let pasteboard = NSPasteboardItem()
            pasteboard.setData(Data(token.uuidString.utf8), forType: .init(TimelineSessionInteraction.dragType.identifier))
            let item = NSDraggingItem(pasteboardWriter: pasteboard)
            let size = CGSize(width: min(max(downTarget.frame.width, 100), 240), height: 44)
            let image = NSImage(size: size)
            image.lockFocus()
            NSColor.controlBackgroundColor.withAlphaComponent(0.9).setFill()
            NSBezierPath(roundedRect: CGRect(origin: .zero, size: size), xRadius: 8, yRadius: 8).fill()
            (downTarget.reference.title as NSString).draw(in: CGRect(x: 10, y: 12, width: size.width - 20, height: 22), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor])
            image.unlockFocus()
            item.setDraggingFrame(CGRect(x: downPoint.x - 20, y: downPoint.y - 22, width: size.width, height: size.height), contents: image)
            let session = beginDraggingSession(with: [item], event: event, source: self)
            session.animatesToStartingPositionsOnCancelOrFail = true
        }
        override func mouseUp(with event: NSEvent) {
            if !hasDragged, let downTarget { configuration?.onTap(downTarget) }
            downPoint = nil
            downTarget = nil
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { context == .withinApplication ? .move : [] }
        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            if let activeToken { configuration?.interaction.finishDrag(token: activeToken) }
            activeToken = nil
            downPoint = nil
            downTarget = nil
        }
    }
}
#else
private struct TimelineNativeDragSource: UIViewRepresentable {
    var interaction: TimelineSessionInteraction
    var targets: [TimelineSessionTarget]
    var fallback: TimelineSessionReference?
    var hourHeight: CGFloat
    var onPrepare: (TimelineSessionTarget, CGPoint) -> Void
    var onTap: (TimelineSessionTarget) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(configuration: self) }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let drag = UIDragInteraction(delegate: context.coordinator)
        drag.isEnabled = true
        view.addInteraction(drag)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:))))
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.configuration = self }

    // On iOS every session keeps its own view (see timelineSessionDragLayer).
    final class Coordinator: NSObject, UIDragInteractionDelegate {
        var configuration: TimelineNativeDragSource
        private var activeToken: UUID?
        init(configuration: TimelineNativeDragSource) { self.configuration = configuration }

        private func target(in view: UIView) -> TimelineSessionTarget? {
            configuration.fallback.map { TimelineSessionTarget(reference: $0, frame: view.bounds, visibleStart: $0.start) }
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view, let target = target(in: view) else { return }
            configuration.onTap(target)
        }
        func dragInteraction(_ drag: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
            guard let view = drag.view, let target = target(in: view) else { return [] }
            configuration.onPrepare(target, session.location(in: view))
            let provider = configuration.interaction.begin(target.reference)
            activeToken = configuration.interaction.dragToken
            let item = UIDragItem(itemProvider: provider)
            let title = target.reference.title
            item.previewProvider = {
                let label = UILabel(frame: CGRect(x: 0, y: 0, width: 220, height: 44))
                label.text = title
                label.textAlignment = .center
                label.font = .systemFont(ofSize: 14)
                label.backgroundColor = .secondarySystemBackground
                label.layer.cornerRadius = 8
                label.clipsToBounds = true
                return UIDragPreview(view: label)
            }
            return [item]
        }
        func dragInteraction(_ interaction: UIDragInteraction, sessionAllowsMoveOperation session: UIDragSession) -> Bool { true }
        func dragInteraction(_ interaction: UIDragInteraction, sessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool { true }
        func dragInteraction(_ interaction: UIDragInteraction, session: UIDragSession, didEndWith operation: UIDropOperation) {
            if let activeToken { configuration.interaction.finishDrag(token: activeToken) }
            activeToken = nil
        }
    }
}
#endif

private struct TimelineSessionDropDelegate: DropDelegate {
    var interaction: TimelineSessionInteraction
    var day: Date
    var originY: CGFloat
    var hourHeight: CGFloat
    var calendar: Calendar
    /// The session under a drop location, if any; nil means empty time.
    var target: (CGPoint) -> TimelineSessionReference?
    /// Whether a preview over `target` belongs to this drop area.
    var owns: (TimelineSessionReference?) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        interaction.source != nil && info.hasItemsConforming(to: [TimelineSessionInteraction.dragType])
    }

    func dropEntered(info: DropInfo) { update(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { update(info); return DropProposal(operation: .move) }
    func dropExited(info: DropInfo) {
        if let preview = interaction.preview, calendar.isDate(preview.day, inSameDayAs: day), owns(preview.target) { interaction.preview = nil }
    }

    private func update(_ info: DropInfo) {
        guard let source = interaction.source else { return }
        interaction.isActivelyDragging = true
        let target = target(info.location)
        let isLink = target.map { $0.kind != source.kind } ?? false
        let start = isLink ? source.start : TimelineSessionDragPolicy.snappedStart(on: day, y: Double(info.location.y + originY), hourHeight: Double(hourHeight), grabOffset: interaction.grabOffset, calendar: calendar)
        let preview = TimelineSessionInteraction.Preview(day: calendar.startOfDay(for: day), start: start, end: start.addingTimeInterval(source.duration), target: target, isLink: isLink)
        if interaction.preview != preview { interaction.preview = preview }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let source = interaction.source, let provider = info.itemProviders(for: [TimelineSessionInteraction.dragType]).first else { return false }
        update(info)
        guard let preview = interaction.preview else { return false }
        let target = preview.target
        let token = interaction.dragToken
        provider.loadDataRepresentation(forTypeIdentifier: TimelineSessionInteraction.dragType.identifier) { data, _ in
            Task { @MainActor in
                guard interaction.dragToken == token else { return }
                guard data == Data(token.uuidString.utf8) else {
                    interaction.error = "Could not read the dragged session. Please try again."
                    interaction.finishDrag(token: token)
                    return
                }
                interaction.commitDrop(source: source, target: target, start: preview.start)
                interaction.finishDrag(token: token)
            }
        }
        interaction.preview = nil
        return true
    }
}

struct TimelineSessionDragPreview: View {
    var interaction: TimelineSessionInteraction
    var day: Date
    var width: CGFloat
    var hourHeight: CGFloat
    var calendar: Calendar
    var plannedColumnOffset: CGFloat? = nil

    @ViewBuilder var body: some View {
        if let preview = interaction.preview, calendar.isDate(preview.day, inSameDayAs: day) {
            let y = max(0, preview.start.timeIntervalSince(calendar.startOfDay(for: day)) / 3600 * hourHeight)
            let height = max(4, preview.end.timeIntervalSince(preview.start) / 3600 * hourHeight)
            ZStack(alignment: .topLeading) {
                if !preview.isLink {
                    RoundedRectangle(cornerRadius: 8).fill(Color.blue.opacity(0.16))
                        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color.blue, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
                        .frame(width: max(width - 12, 1), height: height)
                        .offset(x: 6, y: y)
                }
                VStack(alignment: .leading, spacing: 2) {
                    if preview.isLink { Text("Link to \(preview.target?.title ?? "plan")").font(.caption.bold()) }
                    Text("\(DateFormatting.clockTime24Hour(preview.start, calendar: calendar))–\(DateFormatting.clockTime24Hour(preview.end, calendar: calendar))")
                        .font(AppTypography.number(.caption))
                }
                .padding(7)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .offset(x: 6, y: preview.isLink ? max(0, (preview.target?.start ?? preview.start).timeIntervalSince(calendar.startOfDay(for: day)) / 3600 * hourHeight - 36) : max(0, y - 32))
            }
            .offset(x: (preview.target?.kind ?? interaction.source?.kind) == .plan ? (plannedColumnOffset ?? 0) : 0)
            .allowsHitTesting(false)
        }
    }
}

struct TimelineSessionUndoNotice: View {
    var interaction: TimelineSessionInteraction
    @ViewBuilder var body: some View {
        if let notice = interaction.notice {
            HStack {
                Text(notice)
                Button("Undo") { interaction.undo() }.buttonStyle(.bordered)
            }
            .padding(10)
            .background(.regularMaterial, in: Capsule())
            .padding(.bottom, 76)
        }
    }
}

@MainActor @Observable
final class ActualCalendarSelection {
    var ids: Set<UUID>
    let plan: ScheduledPlanLink
    init(plan: ScheduledPlanLink, ids: Set<UUID>) { self.plan = plan; self.ids = ids }
    func toggle(_ id: UUID) { if ids.contains(id) { ids.remove(id) } else { ids.insert(id) } }
}

struct ActualSelectionMark: View {
    @Environment(\.calendarControlPalette) private var palette
    var selection: ActualCalendarSelection?
    var actualID: UUID
    @ViewBuilder var body: some View {
        if selection?.ids.contains(actualID) == true {
            RoundedRectangle(cornerRadius: 8).stroke(palette?.accent.color ?? .blue, lineWidth: 3)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(palette?.onAccent.color ?? .white, palette?.accent.color ?? .blue).padding(4)
                }
                .allowsHitTesting(false)
        }
    }
}

struct ActualSessionCalendarPickerView: View {
    let store: CalendarStore
    let plan: ScheduledPlanLink
    var onComplete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(TimelineSessionInteraction.self) private var interaction
    @State private var selection: ActualCalendarSelection
    @State private var date: Date
    @State private var mode: CalendarViewMode = .day
    @State private var isShowingDate = false
    @State private var isShowingReassignment = false
    @State private var error: String?

    init(store: CalendarStore, plan: ScheduledPlanLink, onComplete: @escaping () -> Void) {
        self.store = store; self.plan = plan; self.onComplete = onComplete
        _date = State(initialValue: plan.start)
        _selection = State(initialValue: ActualCalendarSelection(plan: plan, ids: Set(store.actualSessionsLinked(to: plan).map(\.id))))
    }

    private var durationText: String {
        let seconds = selection.ids.compactMap { store.actualSession(id: $0) }.reduce(0) { $0 + $1.endTime.timeIntervalSince($1.startTime) }
        let minutes = Int(seconds / 60)
        return "\(selection.ids.count) selected · \(minutes / 60)h \(minutes % 60)m"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { date = Calendar.current.date(byAdding: .day, value: mode == .week ? -7 : -1, to: date) ?? date } label: { Image(systemName: "chevron.left") }
                DatePicker("Date", selection: $date, displayedComponents: .date).labelsHidden()
                Button { date = Calendar.current.date(byAdding: .day, value: mode == .week ? 7 : 1, to: date) ?? date } label: { Image(systemName: "chevron.right") }
                Spacer()
            }.padding(10)
            Group {
                if mode == .week {
                    WeekTimelineView(store: store, anchorDate: $date, viewMode: $mode, onSelectDate: { date = $0; mode = .day }, onShowQuickCalendar: { isShowingDate = true }, actualSelection: selection)
                } else {
                    DayTimelineView(store: store, displayedDate: $date, viewMode: $mode, onShowQuickCalendar: { isShowingDate = true }, actualSelection: selection)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .calendarCanvasBackground()
        .overlay(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Choose actual sessions for “\(plan.title)”").font(AppTypography.text(.headline)).lineLimit(2)
                HStack {
                    Text(durationText).font(AppTypography.number(.caption))
                    Spacer()
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Link \(selection.ids.count) Sessions") { save(allowReassignment: false) }
                        .calendarProminentButtonStyle()
                        .disabled(selection.ids.isEmpty)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .calendarControlTint()
            .padding(12)
        }
        #if os(macOS)
        .frame(minWidth: 640, idealWidth: 920, minHeight: 560, idealHeight: 700)
        #endif
        .presentationDetents([.large])
        .calendarControlTint(onCalendarSurface: true)
        .sheet(isPresented: $isShowingDate) { DatePicker("Choose date", selection: $date, displayedComponents: .date).datePickerStyle(.graphical).padding() }
        .alert("Could Not Link Sessions", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") }
        .confirmationDialog("Replace existing plan links?", isPresented: $isShowingReassignment, titleVisibility: .visible) {
            Button("Replace Links") { save(allowReassignment: true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Some selected sessions belong to another plan. Their time and details will be kept.") }
    }

    private func save(allowReassignment: Bool) {
        do {
            let receipt = try store.associateActualSessions(Array(selection.ids), with: plan, allowReassignment: allowReassignment, replaceSelection: true)
            interaction.publishAssociation(receipt)
            onComplete()
            dismiss()
        } catch TimelineSessionInteractionError.alreadyLinked { isShowingReassignment = true }
        catch { self.error = error.localizedDescription }
    }
}

extension TimelineDisplayItem {
    var sessionReference: TimelineSessionReference? {
        guard kind != .runningTimer else { return nil }
        return .init(kind: kind == .actualSession ? .actual : .plan, sourceID: sourceID, start: startTime, end: endTime, title: title)
    }
}

extension WeekTimelineItem {
    var sessionReference: TimelineSessionReference {
        .init(kind: kind == .actual ? .actual : .plan, sourceID: {
            switch selection { case let .actualSession(id): id; case let .scheduledEvent(id, _): id }
        }(), start: startTime, end: endTime, title: title)
    }
}
