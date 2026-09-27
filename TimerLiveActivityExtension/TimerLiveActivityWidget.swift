import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct TimerLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            TimerLockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.92))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    TimerActivityIcon(symbolName: context.attributes.symbolName, size: 22)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    TimerActivityTimeView(context: context, style: .title3)
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title)
                        .font(AppTypography.text(.title3, weight: .semibold))
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    TimerActivityControls(context: context)
                }
            } compactLeading: {
                TimerActivityIcon(symbolName: context.attributes.symbolName, size: 16)
            } compactTrailing: {
                TimerActivityTimeView(context: context, style: .caption)
                    .frame(maxWidth: 64)
            } minimal: {
                TimerActivityIcon(symbolName: context.attributes.symbolName, size: 15)
            }
            .keylineTint(.accentColor)
        }
    }
}

private struct TimerLockScreenView: View {
    let context: ActivityViewContext<TimerActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                TimerActivityIcon(symbolName: context.attributes.symbolName, size: 24)

                Text(context.attributes.title)
                    .font(AppTypography.text(.title3, weight: .semibold))
                    .lineLimit(1)

                Spacer(minLength: 8)

                TimerActivityTimeView(context: context, style: .title2)
            }

            TimerActivityControls(context: context)
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

private struct TimerActivityControls: View {
    let context: ActivityViewContext<TimerActivityAttributes>

    var body: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)

            Button(intent: ToggleTimerPauseIntent(timerID: context.attributes.timerID)) {
                Image(systemName: context.state.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 48, height: 48)
            }
            .buttonBorderShape(.circle)
            .tint(.white.opacity(0.18))
            .accessibilityLabel(context.state.isPaused ? "Resume" : "Pause")

            Button(intent: FinishTimerIntent(timerID: context.attributes.timerID)) {
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .bold))
                    .frame(width: 48, height: 48)
            }
            .buttonBorderShape(.circle)
            .tint(.accentColor)
            .accessibilityLabel("Finish")

            Spacer(minLength: 0)
        }
        .buttonStyle(.borderedProminent)
    }
}

private struct TimerActivityTimeView: View {
    let context: ActivityViewContext<TimerActivityAttributes>
    let style: Font.TextStyle

    var body: some View {
        Group {
            if context.state.isPaused {
                Text(Self.formattedClock(context.state.frozenSeconds))
            } else if context.attributes.isCountdown,
                      let endDate = context.state.displayEndDate {
                Text(timerInterval: Date()...endDate, countsDown: true)
            } else if let startDate = context.state.displayStartDate {
                Text(timerInterval: startDate...Date.distantFuture, countsDown: false)
            } else {
                Text(Self.formattedClock(context.state.frozenSeconds))
            }
        }
        .font(AppTypography.number(style, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }

    private static func formattedClock(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded(.down)))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remainingSeconds = seconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        }
        return String(format: "%02d:%02d", minutes, remainingSeconds)
    }
}

private struct TimerActivityIcon: View {
    let symbolName: String
    let size: CGFloat

    var body: some View {
        Group {
            if isSystemImageName {
                Image(systemName: symbolName)
            } else {
                Text(symbolName)
            }
        }
        .font(.system(size: size, weight: .semibold))
        .foregroundStyle(Color.accentColor)
        .lineLimit(1)
    }

    private var isSystemImageName: Bool {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        return !symbolName.isEmpty && symbolName.rangeOfCharacter(from: allowed.inverted) == nil
    }
}
