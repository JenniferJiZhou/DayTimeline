import SwiftUI

/// The same compact control is used by Actual details, Edit, and Log Actual.
struct OffTaskEditor: View {
    static let title = "Drifting"
    @Environment(\.calendar) private var calendar
    @Binding var configuration: ActualOffTask?
    let startTime: Date
    let endTime: Date
    let color: Color
    var onSliderEditingChanged: ((Bool) -> Void)? = nil
    @State private var resizing: (source: ActualOffTask?, result: ActualOffTask?)?
    @State private var disabledDraft: ActualOffTask?
    @State private var isDisabledBySlider = false

    private var duration: TimeInterval { endTime.timeIntervalSince(startTime) }
    private var intensity: Binding<Double> {
        Binding(get: { (configuration?.resolvedIntensity ?? 0) * 100 }, set: { value in
            if value <= 0 {
                if let configuration { disabledDraft = configuration }
                isDisabledBySlider = true
                configuration = nil
            } else {
                let isRestoring = configuration == nil
                updateDraft(configuration ?? disabledDraft ?? ActualOffTask(mode: .whole)) {
                    $0.settingIntensity(value / 100)
                }
                disabledDraft = nil
                isDisabledBySlider = false
                if isRestoring { clipForSessionResize() }
            }
        })
    }
    private var mode: Binding<ActualOffTask.Mode> {
        Binding(get: { configuration?.mode ?? .whole }, set: { value in
            let current = configuration ?? ActualOffTask(mode: value)
            let displayedIntensity = current.resolvedIntensity
            updateDraft(current) { source in
                var updated = source
                if value == .whole {
                    // Whole creates new coverage at the displayed degree;
                    // keep old mixed bands intact if switched back to Part.
                    let inherited = source.intensity ?? ActualOffTask.legacyIntensity
                    updated.ranges = source.ranges.map {
                        .init(start: $0.start, end: $0.end, intensity: $0.intensity ?? inherited)
                    }
                    updated.intensity = displayedIntensity
                }
                updated.mode = value
                if value == .partial, updated.ranges.isEmpty {
                    updated.ranges = [.init(start: 0, end: min(600, max(0, duration)))]
                }
                return updated
            }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                headerRow(compact: false)
                headerRow(compact: true)
            }

            HStack(spacing: 10) {
                Slider(value: intensity, in: 0...100) { Text("Drifting intensity") }
                    onEditingChanged: { onSliderEditingChanged?($0) }
                    .labelsHidden()
                    .accessibilityValue("\(Int(intensity.wrappedValue.rounded())) percent")
                Text("\(Int(intensity.wrappedValue.rounded()))%")
                    .font(AppTypography.number(.caption))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 34, alignment: .trailing)
            }

            if configuration != nil {
                if configuration?.mode == .partial {
                    ForEach(Array((configuration?.ranges ?? []).indices), id: \.self) { index in
                        rangeRow(index)
                    }
                    Button("Add time range", systemImage: "plus") { addRange() }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                    if configuration?.isValid(duration: duration) == false {
                        Text("Choose a start and end within this session.")
                            .font(AppTypography.text(.caption))
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .onChange(of: startTime) { _, _ in clipForSessionResize() }
        .onChange(of: endTime) { _, _ in clipForSessionResize() }
        .onChange(of: configuration) { _, new in
            if new != nil { disabledDraft = nil; isDisabledBySlider = false }
        }
    }

    private func headerRow(compact: Bool) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(Self.title)
                ZStack {
                    color.opacity(0.7)
                    if let configuration {
                        OffTaskCheckerboard(color: color,
                            bands: [.init(start: 0, end: 1, intensity: configuration.resolvedIntensity)])
                    }
                }
                .frame(width: 44, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityHidden(true)
            }
            .fixedSize()

            Spacer(minLength: 0)

            if configuration != nil {
                if compact {
                    coveragePicker.pickerStyle(.menu).fixedSize()
                } else {
                    coveragePicker.pickerStyle(.segmented).fixedSize()
                }
            }
        }
    }

    private var coveragePicker: some View {
        Picker("Coverage", selection: mode) {
            Text("Whole session").tag(ActualOffTask.Mode.whole)
            Text("Part of session").tag(ActualOffTask.Mode.partial)
        }
        .labelsHidden()
        .accessibilityLabel("Coverage")
    }

    private func clipForSessionResize() {
        guard duration > 0 else { return }
        // Keep the uncommitted source while the user adjusts both endpoints;
        // a temporary shorter duration must not erase minutes before Save.
        let current = isDisabledBySlider ? disabledDraft : configuration
        let source = resizing.flatMap { current == $0.result ? $0.source : nil } ?? current
        let result = source?.normalized(duration: duration)
        resizing = (source, result)
        if isDisabledBySlider { disabledDraft = result }
        else { configuration = result }
    }

    /// Degree/coverage changes must also update the protected resize source;
    /// otherwise a temporary clip becomes permanent when either changes.
    private func updateDraft(_ current: ActualOffTask, transform: (ActualOffTask) -> ActualOffTask) {
        let updated = transform(current)
        if let previous = resizing, current == previous.result {
            resizing = (previous.source.map(transform), updated)
        }
        configuration = updated
    }

    private func rangeRow(_ index: Int) -> some View {
        ViewThatFits(in: .horizontal) {
        HStack(spacing: 6) {
            DatePicker("Range \(index + 1) start", selection: dateBinding(index, isEnd: false),
                in: startTime...max(endTime, startTime), displayedComponents: dateComponents)
                .labelsHidden()
                .datePickerStyle(.compact)
            Text("–").foregroundStyle(.secondary)
            DatePicker("Range \(index + 1) end", selection: dateBinding(index, isEnd: true),
                in: startTime...max(endTime, startTime), displayedComponents: dateComponents)
                .labelsHidden()
                .datePickerStyle(.compact)
            Spacer(minLength: 0)
            Button {
                guard configuration?.ranges.indices.contains(index) == true else { return }
                configuration?.ranges.remove(at: index)
            } label: { Image(systemName: "minus.circle") }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Remove time range \(index + 1)")
        }
        VStack(alignment: .leading, spacing: 6) {
            DatePicker("Start", selection: dateBinding(index, isEnd: false),
                in: startTime...max(endTime, startTime), displayedComponents: dateComponents)
                .datePickerStyle(.compact)
            HStack {
                DatePicker("End", selection: dateBinding(index, isEnd: true),
                    in: startTime...max(endTime, startTime), displayedComponents: dateComponents)
                    .datePickerStyle(.compact)
                Button {
                    guard configuration?.ranges.indices.contains(index) == true else { return }
                    configuration?.ranges.remove(at: index)
                } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove time range \(index + 1)")
            }
        }
        }
    }

    private var dateComponents: DatePickerComponents {
        calendar.isDate(startTime, inSameDayAs: endTime) ? [.hourAndMinute] : [.date, .hourAndMinute]
    }

    private func dateBinding(_ index: Int, isEnd: Bool) -> Binding<Date> {
        Binding(get: {
            guard let ranges = configuration?.ranges, ranges.indices.contains(index) else { return startTime }
            return startTime.addingTimeInterval(isEnd ? ranges[index].end : ranges[index].start)
        }, set: { date in
            guard var updated = configuration, updated.ranges.indices.contains(index) else { return }
            if isEnd { updated.ranges[index].end = date.timeIntervalSince(startTime) }
            else { updated.ranges[index].start = date.timeIntervalSince(startTime) }
            configuration = updated
        })
    }

    private func addRange() {
        configuration = configuration?.addingRange(duration: duration)
    }
}

struct ActualOffTaskDetailEditor: View {
    let store: CalendarStore
    let session: ActualSession
    let sessionInteraction: TimelineSessionInteraction
    @State private var configuration: ActualOffTask?
    @State private var errorMessage: String?
    @State private var editorID = UUID()
    @State private var isSliding = false

    private var duration: TimeInterval { session.endTime.timeIntervalSince(session.startTime) }

    init(store: CalendarStore, session: ActualSession, sessionInteraction: TimelineSessionInteraction) {
        self.store = store
        self.session = session
        self.sessionInteraction = sessionInteraction
        _configuration = State(initialValue: session.offTask)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OffTaskEditor(configuration: $configuration, startTime: session.startTime,
                endTime: session.endTime, color: CategoryColor.color(for: session.category.colorName),
                onSliderEditingChanged: { editing in
                    isSliding = editing
                    if !editing { commit() }
                })
                .id(editorID)
            if let errorMessage {
                Text(errorMessage).font(AppTypography.text(.caption)).foregroundStyle(.red)
            }
        }
        .onChange(of: configuration) { _, _ in
            if !isSliding { commit() }
        }
        .onChange(of: session.offTask) { old, new in
            if configuration == old { configuration = new; editorID = UUID() }
        }
        .calendarControlTint()
    }

    /// Saves valid drafts as they change; the undo notice restores the previous Drifting.
    private func commit() {
        guard configuration != session.offTask,
              configuration?.isValid(duration: duration) != false else { return }
        let previous = session.offTask
        let sessionID = session.id
        do {
            try store.setActualOffTask(id: sessionID, configuration: configuration)
            configuration = configuration?.normalized(duration: duration)
            errorMessage = nil
            sessionInteraction.publishUndo("Drifting updated") {
                try store.setActualOffTask(id: sessionID, configuration: previous)
            }
        } catch { errorMessage = error.localizedDescription }
    }
}
