import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct AppCaptureLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AppCaptureActivityAttributes.self) { context in
            AppCaptureLockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.92))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    AppCaptureActivityIcon(context: context, size: 22)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    AppCaptureElapsedTime(context: context, style: .title3)
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title)
                        .font(AppTypography.text(.title3, weight: .semibold))
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    AppCaptureFinishButton(context: context)
                }
            } compactLeading: {
                AppCaptureActivityIcon(context: context, size: 16)
            } compactTrailing: {
                AppCaptureElapsedTime(context: context, style: .caption)
                    .frame(maxWidth: 64)
            } minimal: {
                AppCaptureActivityIcon(context: context, size: 15)
            }
            .keylineTint(appCaptureColor(named: context.attributes.accentColorName))
        }
    }
}

private struct AppCaptureLockScreenView: View {
    let context: ActivityViewContext<AppCaptureActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AppCaptureActivityIcon(context: context, size: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title)
                        .font(AppTypography.text(.title3, weight: .semibold))
                        .lineLimit(1)
                    Text(CategoryNameFormatting.displayName(context.attributes.categoryName))
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                AppCaptureElapsedTime(context: context, style: .title2)
            }

            AppCaptureFinishButton(context: context)
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

private struct AppCaptureFinishButton: View {
    let context: ActivityViewContext<AppCaptureActivityAttributes>

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            Button(
                intent: FinishAppCaptureIntent(
                    templateID: context.attributes.templateID
                )
            ) {
                Label("Finish", systemImage: "checkmark")
                    .font(AppTypography.text(.subheadline, weight: .semibold))
                    .frame(minWidth: 112, minHeight: 42)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(appCaptureColor(named: context.attributes.accentColorName))
            .accessibilityLabel("Finish App Capture")
            Spacer(minLength: 0)
        }
    }
}

private struct AppCaptureElapsedTime: View {
    let context: ActivityViewContext<AppCaptureActivityAttributes>
    let style: Font.TextStyle

    var body: some View {
        Text(
            timerInterval: context.state.displayStartDate...Date.distantFuture,
            countsDown: false
        )
        .font(AppTypography.number(style, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }
}

private struct AppCaptureActivityIcon: View {
    let context: ActivityViewContext<AppCaptureActivityAttributes>
    let size: CGFloat

    var body: some View {
        Image(systemName: context.attributes.symbolName)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(appCaptureColor(named: context.attributes.accentColorName))
    }
}

private func appCaptureColor(named name: String) -> Color {
    switch name.lowercased() {
    case "red": .red
    case "orange": .orange
    case "yellow": .yellow
    case "green": .green
    case "mint": .mint
    case "teal": .teal
    case "cyan": .cyan
    case "indigo": .indigo
    case "purple": .purple
    case "pink": .pink
    default: .blue
    }
}
