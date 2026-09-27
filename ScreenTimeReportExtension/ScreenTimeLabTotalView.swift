import Charts
import FamilyControls
import SwiftUI

struct ScreenTimeLabTotalView: View {
    let configuration: ScreenTimeLabConfiguration
    @State private var selectedHour: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 6) {
                Text(configuration.totalActivity)
                    .font(AppTypography.number(size: 34, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text("Total activity today")
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Hourly Activity")
                    .font(AppTypography.text(.headline))

                Chart(configuration.hourlyUsage) { usage in
                    BarMark(
                        x: .value("Hour", usage.hour),
                        y: .value("Minutes", usage.duration / 60)
                    )
                    .foregroundStyle(Color.accentColor.gradient)
                    .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks(values: [0, 3, 6, 9, 12, 15, 18, 21]) { value in
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel {
                            if let hour = value.as(Int.self) {
                                Text(String(format: "%02d", hour))
                                    .font(AppTypography.number(.caption2))
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .frame(height: 190)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Top App by Hour")
                    .font(AppTypography.text(.headline))

                if configuration.hourlyTopApplications.isEmpty {
                    Text("No hourly app activity is available yet.")
                        .font(AppTypography.text(.footnote))
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(configuration.hourlyTopApplications) { application in
                                Button {
                                    selectedHour = application.hour
                                } label: {
                                    hourlyTopAppCard(application)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if let selectedHourDetails {
                hourlyDetailSection(selectedHourDetails)
            }

            Divider()

            approximateTimelineSection

            Divider()

            Text("Most Used Apps")
                .font(AppTypography.text(.headline))

            if configuration.applications.isEmpty {
                Text("No app activity is available yet.")
                    .font(AppTypography.text(.footnote))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                VStack(spacing: 13) {
                    ForEach(configuration.applications) { application in
                        applicationRow(application)
                    }
                }
            }
        }
        .environment(\.font, AppTypography.text(.body))
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if selectedHour == nil {
                selectedHour = configuration.hourlyDetails.last?.hour
            }
        }
    }

    private func applicationRow(_ application: ScreenTimeAppUsage) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Label(application.token)
                    .labelStyle(.titleAndIcon)
                    .font(AppTypography.text(.subheadline))
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(formattedDuration(application.duration))
                    .font(AppTypography.number(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            ProgressView(
                value: application.duration,
                total: max(maximumApplicationDuration, 1)
            )
            .tint(.accentColor)
        }
    }

    private func hourlyTopAppCard(_ application: ScreenTimeHourlyTopApp) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(hourRange(application.hour))
                .font(AppTypography.number(.caption, weight: .semibold))
                .foregroundStyle(.secondary)

            Label(application.token)
                .labelStyle(.titleAndIcon)
                .font(AppTypography.text(.subheadline))
                .lineLimit(1)

            HStack(spacing: 6) {
                Text(formattedDuration(application.duration))
                    .font(AppTypography.number(.caption, weight: .medium))
                    .monospacedDigit()

                Text("·")
                    .foregroundStyle(.tertiary)

                Text(application.share, format: .percent.precision(.fractionLength(0)))
                    .font(AppTypography.number(.caption, weight: .medium))
            }
            .font(AppTypography.text(.caption, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .frame(width: 138, alignment: .leading)
        .padding(12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    selectedHour == application.hour ? Color.accentColor : Color.clear,
                    lineWidth: 2
                )
        )
    }

    private var selectedHourDetails: ScreenTimeHourlyDetail? {
        guard let selectedHour else { return nil }
        return configuration.hourlyDetails.first { $0.hour == selectedHour }
    }

    private func hourlyDetailSection(_ detail: ScreenTimeHourlyDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(hourRange(detail.hour)) Details")
                    .font(AppTypography.text(.subheadline, weight: .semibold))

                Spacer()

                Text("Total \(formattedDuration(detail.totalDuration))")
                    .font(AppTypography.number(.caption))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(detail.applications) { application in
                        hourlyDetailCard(application)
                    }
                }
            }
        }
    }

    private func hourlyDetailCard(_ application: ScreenTimeHourlyAppUsage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(application.token)
                .labelStyle(.titleAndIcon)
                .font(AppTypography.text(.subheadline))
                .lineLimit(1)

            Text(formattedDuration(application.duration))
                .font(AppTypography.number(.callout, weight: .semibold))
                .monospacedDigit()

            Text(application.share, format: .percent.precision(.fractionLength(0)))
                .font(AppTypography.number(.caption))
                .foregroundStyle(.secondary)
        }
        .frame(width: 138, alignment: .leading)
        .padding(12)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private var approximateTimelineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Approximate Timeline Preview")
                .font(AppTypography.text(.headline))

            Text("Durations are accurate within each hour; block order and exact timing are estimated.")
                .font(AppTypography.text(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Label("Drag inside this panel to browse hours", systemImage: "hand.draw")
                .font(AppTypography.text(.caption2, weight: .medium))
                .foregroundStyle(.secondary)

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 0) {
                    ForEach(configuration.approximateHours) { hour in
                        approximateHourRow(hour)
                    }
                }
            }
            .frame(height: 580)
            .contentShape(Rectangle())
            .scrollBounceBehavior(.basedOnSize)
            .background(Color.secondary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.accentColor.opacity(0.32), lineWidth: 1.5)
            )
        }
    }

    private func approximateHourRow(_ hour: ScreenTimeApproximateHour) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(String(format: "%02d:00", hour.hour))
                .font(AppTypography.number(.caption))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 42, alignment: .trailing)

            VStack(spacing: 1) {
                ForEach(Array(hour.blocks.enumerated()), id: \.offset) { _, block in
                    approximateBlock(block)
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 180, maxHeight: 180, alignment: .top)
            .overlay(alignment: .bottom) {
                Divider()
            }
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private func approximateBlock(_ block: ScreenTimeApproximateBlock) -> some View {
        let blockHeight = max(10, min(180, block.duration / 3600 * 180))
        let blockColor = approximateBlockColor(block)

        Group {
            if blockHeight >= 22 {
                if let token = block.token {
                    HStack(spacing: 4) {
                        Label(token)
                            .labelStyle(.titleAndIcon)
                            .imageScale(.small)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)

                        Spacer(minLength: 2)

                        Text(formattedDuration(block.duration))
                            .font(AppTypography.number(size: 8, weight: .medium))
                            .monospacedDigit()
                    }
                } else {
                    HStack(spacing: 4) {
                        Text("Other")
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(formattedDuration(block.duration))
                            .font(AppTypography.number(size: 8, weight: .medium))
                            .monospacedDigit()
                    }
                }
            } else {
                Text(formattedDuration(block.duration))
                    .font(AppTypography.number(size: 7, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .font(AppTypography.text(size: 8, weight: .medium))
        .padding(.horizontal, blockHeight >= 22 ? 5 : 2)
        .frame(maxWidth: .infinity, minHeight: blockHeight, maxHeight: blockHeight)
        .background(
            block.isOther ? Color.secondary.opacity(0.12) : blockColor.opacity(0.18),
            in: RoundedRectangle(cornerRadius: 5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(
                    block.isOther ? Color.secondary.opacity(0.25) : blockColor.opacity(0.42),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )
        )
        .clipped()
    }

    private func approximateBlockColor(_ block: ScreenTimeApproximateBlock) -> Color {
        guard !block.isOther else { return .secondary }

        let palette: [Color] = [
            .blue, .pink, .green, .orange,
            .purple, .cyan, .indigo, .mint,
        ]
        return palette[block.colorIndex % palette.count]
    }

    private func hourRange(_ hour: Int) -> String {
        String(format: "%02d:00–%02d:00", hour, (hour + 1) % 24)
    }

    private var maximumApplicationDuration: TimeInterval {
        configuration.applications.first?.duration ?? 0
    }

    private func formattedDuration(_ duration: TimeInterval) -> String {
        let totalMinutes = max(0, Int(duration / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }

        return "\(minutes)m"
    }
}

struct DayTimelineScreenTimeRailView: View {
    let configuration: DayTimelineScreenTimeRailConfiguration

    private let hourHeight: CGFloat = 72

    var body: some View {
        ZStack(alignment: .topLeading) {
            hourGuides

            ForEach(configuration.hours) { hour in
                VStack(spacing: 1) {
                    ForEach(Array(hour.blocks.enumerated()), id: \.offset) { _, block in
                        railBlock(block)
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: hourHeight, maxHeight: hourHeight, alignment: .top)
                .clipped()
                .offset(y: CGFloat(hour.hour) * hourHeight)
            }
        }
        .frame(maxWidth: .infinity, minHeight: hourHeight * 24, maxHeight: hourHeight * 24, alignment: .topLeading)
    }

    private var hourGuides: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { _ in
                Rectangle()
                    .fill(Color.secondary.opacity(0.12))
                    .frame(height: 1)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .frame(height: hourHeight)
            }
        }
    }

    @ViewBuilder
    private func railBlock(_ block: DayTimelineScreenTimeRailBlock) -> some View {
        let rawHeight = block.duration / 3600 * hourHeight
        let height = max(6, min(hourHeight, rawHeight))
        let color = railColor(block)

        Group {
            if height >= 16, let token = block.token {
                HStack(spacing: 2) {
                    Label(token)
                        .labelStyle(.iconOnly)
                        .imageScale(.small)

                    Text(formattedRailDuration(block.duration))
                        .font(AppTypography.number(size: 7, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .monospacedDigit()
                }
            } else {
                Text(formattedRailDuration(block.duration))
                    .font(AppTypography.number(size: 7, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .monospacedDigit()
            }
        }
        .font(AppTypography.text(size: 7, weight: .semibold))
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .background(
            block.isOther ? Color.secondary.opacity(0.14) : color.opacity(0.20),
            in: RoundedRectangle(cornerRadius: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(
                    block.isOther ? Color.secondary.opacity(0.28) : color.opacity(0.46),
                    style: StrokeStyle(lineWidth: 0.8, dash: [3, 2])
                )
        )
    }

    private func formattedRailDuration(_ duration: TimeInterval) -> String {
        let minutes = max(1, Int(duration / 60))
        return "\(minutes)m"
    }

    private func railColor(_ block: DayTimelineScreenTimeRailBlock) -> Color {
        guard !block.isOther else { return .secondary }
        let palette: [Color] = [.blue, .pink, .green, .orange, .purple, .cyan, .indigo, .mint]
        return palette[block.colorIndex % palette.count]
    }
}
