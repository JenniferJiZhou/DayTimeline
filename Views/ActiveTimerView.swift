import SwiftData
import SwiftUI

struct ActiveTimerContainerView: View {
    let store: CalendarStore
    @Bindable var timer: PersistedActiveTimer
    var onMinimize: (() -> Void)?

    var body: some View {
        if timer.focusState == .completed {
            TimerCompletionView(store: store, timer: timer)
        } else {
            ActiveTimerView(timer: timer, onMinimize: onMinimize)
        }
    }
}

struct ActiveTimerView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var timer: PersistedActiveTimer
    var onMinimize: (() -> Void)?

    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        #if os(macOS)
        content
            .frame(minWidth: 720, idealWidth: 820, minHeight: 520, idealHeight: 640)
            .onAppear {
                now = Date()
                completeCountdownIfNeeded(at: now)
            }
            .onReceive(ticker) { date in
                now = date
                completeCountdownIfNeeded(at: date)
            }
        #else
        content
            .onAppear {
                now = Date()
                completeCountdownIfNeeded(at: now)
            }
            .onReceive(ticker) { date in
                now = date
                completeCountdownIfNeeded(at: date)
            }
        #endif
    }

    private var content: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.24),
                    Color.black.opacity(0.92),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: titleAndTimeSpacing) {
                    if !trimmedTitle.isEmpty {
                        Text(trimmedTitle)
                            .font(titleFont)
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }

                    Text(timeText)
                        .font(AppTypography.number(size: timeFontSize, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.55)
                        .lineLimit(1)
                        .padding(.horizontal, 18)
                }

                Spacer()

                HStack(spacing: 14) {
                    Button {
                        togglePause()
                    } label: {
                        Text(timer.focusState == .paused ? "Resume" : "Pause")
                            .font(AppTypography.text(.headline))
                            .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.white.opacity(0.20))

                    Button(role: .destructive) {
                        completeTimer(at: Date())
                    } label: {
                        Text("Finish")
                            .font(AppTypography.text(.headline))
                            .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
                .frame(maxWidth: buttonRowMaxWidth)
                .padding(.horizontal, horizontalPadding)
                .padding(.bottom, bottomPadding)
            }

            if let onMinimize {
                VStack {
                    HStack {
                        Spacer()

                        Button {
                            onMinimize()
                        } label: {
                            Label("Minimize Focus Timer", systemImage: "chevron.down")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white.opacity(0.18))
                        .accessibilityLabel("Minimize Focus Timer")
                        .help("Minimize Focus Timer")
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, topActionPadding)

                    Spacer()
                }
            }
        }
    }

    private var trimmedTitle: String {
        CategoryNameFormatting.title(timer.title, categoryName: timer.categoryName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var titleFont: Font {
        #if os(macOS)
        AppTypography.text(.title, weight: .semibold)
        #else
        AppTypography.text(.title2, weight: .semibold)
        #endif
    }

    private var timeFontSize: CGFloat {
        #if os(macOS)
        124
        #else
        72
        #endif
    }

    private var titleAndTimeSpacing: CGFloat {
        #if os(macOS)
        22
        #else
        14
        #endif
    }

    private var buttonRowMaxWidth: CGFloat {
        #if os(macOS)
        620
        #else
        520
        #endif
    }

    private var horizontalPadding: CGFloat {
        #if os(macOS)
        48
        #else
        24
        #endif
    }

    private var bottomPadding: CGFloat {
        #if os(macOS)
        42
        #else
        28
        #endif
    }

    private var topActionPadding: CGFloat {
        #if os(macOS)
        34
        #else
        18
        #endif
    }

    private var timeText: String {
        switch timer.focusMode {
        case .stopwatch:
            return Self.formattedClock(timer.elapsedSeconds(at: now))
        case .countdown:
            return Self.formattedClock(timer.remainingSeconds(at: now) ?? 0)
        }
    }

    private func togglePause() {
        let action: SharedFocusSessionAction = timer.focusState == .paused ? .resume : .pause
        SharedFocusCoordinator.transition(timer, action: action, in: modelContext)
    }

    private func completeCountdownIfNeeded(at date: Date) {
        guard timer.focusMode == .countdown,
              timer.focusState == .running,
              let remainingSeconds = timer.remainingSeconds(at: date),
              remainingSeconds <= 0
        else {
            return
        }

        completeTimer(at: date.addingTimeInterval(remainingSeconds))
    }

    private func completeTimer(at date: Date) {
        SharedFocusCoordinator.transition(timer, action: .finish, at: date, in: modelContext)
    }

    static func formattedClock(_ seconds: TimeInterval) -> String {
        let wholeSeconds = max(0, Int(seconds.rounded(.down)))
        let hours = wholeSeconds / 3600
        let minutes = (wholeSeconds % 3600) / 60
        let seconds = wholeSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }
}

extension PersistedActiveTimer {
    static func activeTimer(in timers: [PersistedActiveTimer]) -> PersistedActiveTimer? {
        timers
            .filter { $0.focusState != .idle }
            .sorted { $0.updatedAt > $1.updatedAt }
            .first
    }

    var focusMode: FocusTimerMode {
        FocusTimerMode(rawValue: modeRawValue) ?? .stopwatch
    }

    var focusState: FocusTimerState {
        FocusTimerState(rawValue: stateRawValue) ?? .idle
    }

    var linkedItemSelection: LinkedTimeBlockItemSelection? {
        LinkedTimeBlockItemSelection(
            kindRawValue: linkedTaskKindRaw,
            id: linkedTaskId,
            titleSnapshot: linkedTaskTitleSnapshot,
            categoryNameSnapshot: linkedTaskCategoryNameSnapshot,
            dateSnapshot: linkedTaskDateSnapshot,
            deadlineOccurrenceDueDate: linkedDeadlineOccurrenceDueDate
        )
    }

    func elapsedSeconds(at date: Date) -> TimeInterval {
        guard let startedAt else {
            return 0
        }

        let referenceDate: Date
        switch focusState {
        case .paused:
            referenceDate = pausedAt ?? date
        case .completed:
            referenceDate = completedAt ?? updatedAt
        case .running:
            referenceDate = date
        case .idle:
            referenceDate = startedAt
        }

        return max(0, referenceDate.timeIntervalSince(startedAt) - accumulatedPausedSeconds)
    }

    func remainingSeconds(at date: Date) -> TimeInterval? {
        guard focusMode == .countdown,
              let countdownDurationSeconds
        else {
            return nil
        }

        return max(0, countdownDurationSeconds - elapsedSeconds(at: date))
    }

    func togglePause(at currentDate: Date = Date()) {
        switch focusState {
        case .running:
            closeCurrentActiveSegment(at: currentDate)
            pausedAt = currentDate
            stateRawValue = FocusTimerState.paused.rawValue
            updatedAt = currentDate
        case .paused:
            if let pausedAt {
                accumulatedPausedSeconds += max(0, currentDate.timeIntervalSince(pausedAt))
            }
            pausedAt = nil
            currentActiveSegmentStartedAt = currentDate
            stateRawValue = FocusTimerState.running.rawValue
            updatedAt = currentDate
        case .idle, .completed:
            break
        }
    }

    func complete(at date: Date = Date()) {
        switch focusState {
        case .running:
            closeCurrentActiveSegment(at: date)
        case .paused:
            // Timers created before segment tracking may not have closed their
            // first active interval when they were paused.
            if activeSegmentBoundaryValues.isEmpty {
                closeCurrentActiveSegment(at: pausedAt ?? date)
            }
        case .idle, .completed:
            break
        }
        completedAt = date
        pausedAt = nil
        currentActiveSegmentStartedAt = nil
        stateRawValue = FocusTimerState.completed.rawValue
        updatedAt = date
    }

    var activeSegments: [TimerActiveSegment] {
        var segments: [TimerActiveSegment] = []
        var index = 0

        while index + 1 < activeSegmentBoundaryValues.count {
            let start = Date(timeIntervalSinceReferenceDate: activeSegmentBoundaryValues[index])
            let end = Date(timeIntervalSinceReferenceDate: activeSegmentBoundaryValues[index + 1])
            if end > start {
                segments.append(TimerActiveSegment(start: start, end: end))
            }
            index += 2
        }

        if !segments.isEmpty {
            return segments.sorted { $0.start < $1.start }
        }

        // Compatibility for timers saved before active segments existed.
        guard let startedAt else {
            return []
        }
        let legacyEnd = completedAt ?? pausedAt ?? updatedAt
        guard legacyEnd > startedAt else {
            return []
        }
        return [TimerActiveSegment(start: startedAt, end: legacyEnd)]
    }

    private func closeCurrentActiveSegment(at end: Date) {
        let start = currentActiveSegmentStartedAt ?? startedAt
        guard let start, end > start else {
            currentActiveSegmentStartedAt = nil
            return
        }

        activeSegmentBoundaryValues.append(start.timeIntervalSinceReferenceDate)
        activeSegmentBoundaryValues.append(end.timeIntervalSinceReferenceDate)
        currentActiveSegmentStartedAt = nil
    }
}

struct TimerActiveSegment: Equatable {
    let start: Date
    let end: Date
}
