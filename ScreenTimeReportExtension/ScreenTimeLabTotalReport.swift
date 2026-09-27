import DeviceActivity
import ExtensionKit
import ManagedSettings
import SwiftUI

extension DeviceActivityReport.Context {
    static let screenTimeLabTotal = Self("Screen Time Lab Total")
}

struct ScreenTimeLabTotalReport: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .screenTimeLabTotal
    let content: (ScreenTimeLabConfiguration) -> ScreenTimeLabTotalView
    private let minimumDisplayedAppDuration: TimeInterval = 5 * 60

    func makeConfiguration(
        representing data: DeviceActivityResults<DeviceActivityData>
    ) async -> ScreenTimeLabConfiguration {
        let activitySegments = await data
            .flatMap { $0.activitySegments }
            .reduce(into: [DeviceActivityData.ActivitySegment]()) { result, segment in
                result.append(segment)
            }

        let totalActivityDuration = activitySegments.reduce(0) {
            $0 + $1.totalActivityDuration
        }

        let calendar = Calendar.current
        let currentHour = calendar.component(.hour, from: Date())
        let durationByHour = Dictionary(grouping: activitySegments) {
            calendar.component(.hour, from: $0.dateInterval.start)
        }
        .mapValues { segments in
            segments.reduce(0) { $0 + $1.totalActivityDuration }
        }

        let hourlyUsage = (0...currentHour).map { hour in
            ScreenTimeHourlyUsage(
                hour: hour,
                duration: durationByHour[hour, default: 0]
            )
        }

        var applicationDurations: [ApplicationToken: TimeInterval] = [:]
        var applicationDurationsByHour: [Int: [ApplicationToken: TimeInterval]] = [:]

        for segment in activitySegments {
            let hour = calendar.component(.hour, from: segment.dateInterval.start)

            for await category in segment.categories {
                for await activity in category.applications {
                    guard let token = activity.application.token else { continue }

                    applicationDurations[token, default: 0] += activity.totalActivityDuration
                    applicationDurationsByHour[hour, default: [:]][token, default: 0] += activity.totalActivityDuration
                }
            }
        }

        let hourlyTopApplications = applicationDurationsByHour.compactMap { hour, durations -> ScreenTimeHourlyTopApp? in
            let visibleDurations = durations.filter {
                $0.value >= minimumDisplayedAppDuration
            }
            let allAppsTotal = durations.values.reduce(0, +)

            guard let topApplication = visibleDurations.max(by: { $0.value < $1.value }),
                  allAppsTotal > 0
            else {
                return nil
            }

            return ScreenTimeHourlyTopApp(
                hour: hour,
                token: topApplication.key,
                duration: topApplication.value,
                share: topApplication.value / allAppsTotal
            )
        }
        .sorted { $0.hour < $1.hour }

        let hourlyDetails = applicationDurationsByHour.compactMap { hour, durations -> ScreenTimeHourlyDetail? in
            let hourTotal = durationByHour[hour, default: 0]
            let visibleDurations = durations.filter {
                $0.value >= minimumDisplayedAppDuration
            }
            let allAppsTotal = durations.values.reduce(0, +)

            guard allAppsTotal > 0, !visibleDurations.isEmpty else { return nil }

            let applications = visibleDurations
                .map { token, duration in
                    ScreenTimeHourlyAppUsage(
                        token: token,
                        duration: duration,
                        share: duration / allAppsTotal
                    )
                }
                .sorted { $0.duration > $1.duration }

            return ScreenTimeHourlyDetail(
                hour: hour,
                totalDuration: hourTotal,
                applications: applications
            )
        }
        .sorted { $0.hour < $1.hour }

        let approximateHours = applicationDurationsByHour.compactMap { hour, durations -> ScreenTimeApproximateHour? in
            let hourTotal = durationByHour[hour, default: 0]
            guard hourTotal >= 60 else { return nil }

            let visibleApplications = durations
                .filter { $0.value >= minimumDisplayedAppDuration }
                .map { token, duration in
                    ScreenTimeApproximateBlock(
                        token: token,
                        duration: duration,
                        isOther: false,
                        colorIndex: stableColorIndex(for: token)
                    )
                }
                .sorted { $0.duration > $1.duration }

            let visibleDuration = visibleApplications.reduce(0) { $0 + $1.duration }
            let otherDuration = max(0, hourTotal - visibleDuration)
            var blocks = visibleApplications

            if otherDuration >= minimumDisplayedAppDuration {
                blocks.append(
                    ScreenTimeApproximateBlock(
                        token: nil,
                        duration: otherDuration,
                        isOther: true,
                        colorIndex: 0
                    )
                )
            }

            guard !blocks.isEmpty else { return nil }

            return ScreenTimeApproximateHour(
                hour: hour,
                totalDuration: hourTotal,
                blocks: blocks
            )
        }
        .sorted { $0.hour < $1.hour }

        let topApplications = applicationDurations
            .filter { $0.value >= minimumDisplayedAppDuration }
            .map { ScreenTimeAppUsage(token: $0.key, duration: $0.value) }
            .sorted { $0.duration > $1.duration }
            .prefix(8)

        return ScreenTimeLabConfiguration(
            totalActivity: formattedDuration(totalActivityDuration),
            hourlyUsage: hourlyUsage,
            hourlyTopApplications: hourlyTopApplications,
            hourlyDetails: hourlyDetails,
            approximateHours: approximateHours,
            applications: Array(topApplications)
        )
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

    private func stableColorIndex(for token: ApplicationToken) -> Int {
        guard let data = try? JSONEncoder().encode(token) else { return 0 }

        let hash = data.reduce(UInt64(14_695_981_039_346_656_037)) { partialResult, byte in
            (partialResult ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return Int(hash % 8)
    }
}

struct ScreenTimeLabConfiguration {
    let totalActivity: String
    let hourlyUsage: [ScreenTimeHourlyUsage]
    let hourlyTopApplications: [ScreenTimeHourlyTopApp]
    let hourlyDetails: [ScreenTimeHourlyDetail]
    let approximateHours: [ScreenTimeApproximateHour]
    let applications: [ScreenTimeAppUsage]
}

struct ScreenTimeHourlyUsage: Identifiable {
    let hour: Int
    let duration: TimeInterval

    var id: Int { hour }
}

struct ScreenTimeHourlyTopApp: Identifiable {
    let hour: Int
    let token: ApplicationToken
    let duration: TimeInterval
    let share: Double

    var id: Int { hour }
}

struct ScreenTimeHourlyDetail: Identifiable {
    let hour: Int
    let totalDuration: TimeInterval
    let applications: [ScreenTimeHourlyAppUsage]

    var id: Int { hour }
}

struct ScreenTimeHourlyAppUsage: Identifiable {
    let token: ApplicationToken
    let duration: TimeInterval
    let share: Double

    var id: ApplicationToken { token }
}

struct ScreenTimeApproximateHour: Identifiable {
    let hour: Int
    let totalDuration: TimeInterval
    let blocks: [ScreenTimeApproximateBlock]

    var id: Int { hour }
}

struct ScreenTimeApproximateBlock {
    let token: ApplicationToken?
    let duration: TimeInterval
    let isOther: Bool
    let colorIndex: Int
}

struct ScreenTimeAppUsage: Identifiable {
    let token: ApplicationToken
    let duration: TimeInterval

    var id: ApplicationToken { token }
}

extension DeviceActivityReport.Context {
    static let dayTimelineScreenTimeRail = Self("Day Timeline Screen Time Rail")
}

struct DayTimelineScreenTimeRailReport: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .dayTimelineScreenTimeRail
    let content: (DayTimelineScreenTimeRailConfiguration) -> DayTimelineScreenTimeRailView

    private let minimumDisplayedDuration: TimeInterval = 5 * 60

    func makeConfiguration(
        representing data: DeviceActivityResults<DeviceActivityData>
    ) async -> DayTimelineScreenTimeRailConfiguration {
        var durationsByHour: [Int: [ApplicationToken: TimeInterval]] = [:]
        var totalByHour: [Int: TimeInterval] = [:]
        let calendar = Calendar.current

        for await activityData in data {
            for await segment in activityData.activitySegments {
                let hour = calendar.component(.hour, from: segment.dateInterval.start)
                totalByHour[hour, default: 0] += segment.totalActivityDuration

                for await category in segment.categories {
                    for await activity in category.applications {
                        guard let token = activity.application.token else { continue }
                        durationsByHour[hour, default: [:]][token, default: 0] += activity.totalActivityDuration
                    }
                }
            }
        }

        let hours = durationsByHour.compactMap { hour, durations -> DayTimelineScreenTimeRailHour? in
            let visibleBlocks = durations
                .filter { $0.value >= minimumDisplayedDuration }
                .map { token, duration in
                    DayTimelineScreenTimeRailBlock(
                        token: token,
                        duration: duration,
                        isOther: false,
                        colorIndex: stableRailColorIndex(for: token)
                    )
                }
                .sorted { $0.duration > $1.duration }

            let visibleDuration = visibleBlocks.reduce(0) { $0 + $1.duration }
            let otherDuration = max(0, totalByHour[hour, default: 0] - visibleDuration)
            var blocks = visibleBlocks

            if otherDuration >= minimumDisplayedDuration {
                blocks.append(
                    DayTimelineScreenTimeRailBlock(
                        token: nil,
                        duration: otherDuration,
                        isOther: true,
                        colorIndex: 0
                    )
                )
            }

            guard !blocks.isEmpty else { return nil }
            return DayTimelineScreenTimeRailHour(hour: hour, blocks: blocks)
        }
        .sorted { $0.hour < $1.hour }

        return DayTimelineScreenTimeRailConfiguration(hours: hours)
    }

    private func stableRailColorIndex(for token: ApplicationToken) -> Int {
        guard let data = try? JSONEncoder().encode(token) else { return 0 }
        let hash = data.reduce(UInt64(14_695_981_039_346_656_037)) { partialResult, byte in
            (partialResult ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return Int(hash % 8)
    }
}

struct DayTimelineScreenTimeRailConfiguration {
    let hours: [DayTimelineScreenTimeRailHour]
}

struct DayTimelineScreenTimeRailHour: Identifiable {
    let hour: Int
    let blocks: [DayTimelineScreenTimeRailBlock]

    var id: Int { hour }
}

struct DayTimelineScreenTimeRailBlock {
    let token: ApplicationToken?
    let duration: TimeInterval
    let isOther: Bool
    let colorIndex: Int
}
