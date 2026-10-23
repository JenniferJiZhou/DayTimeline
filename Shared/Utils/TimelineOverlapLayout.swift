import CoreGraphics
import Foundation

struct TimelineDisplayItem: Identifiable, Hashable {
    enum Kind: Hashable {
        case scheduledEvent
        case actualSession
        case runningTimer
    }

    var id: String
    var sourceID: UUID
    var kind: Kind
    var title: String
    var category: LifeCategory
    var startTime: Date
    var endTime: Date
    var locationName: String?
    var linkedKind: LinkedTimeBlockItemKind? = nil
    var linkedTaskId: String? = nil
    var linkedTaskTitleSnapshot: String? = nil
    var linkedTaskCategoryNameSnapshot: String? = nil
    var offTask: ActualOffTask? = nil

    func offTaskBands(on day: Date, calendar: Calendar) -> [OffTaskBand] {
        guard kind == .actualSession, let interval = calendar.dateInterval(of: .day, for: day) else { return [] }
        return offTask?.bands(sessionStart: startTime, sessionEnd: endTime,
            visibleStart: interval.start, visibleEnd: interval.end) ?? []
    }
}

struct TimelineLayoutItem: Identifiable {
    var displayItem: TimelineDisplayItem
    var column: Int
    var columnCount: Int
    var y: CGFloat
    var height: CGFloat

    var id: String {
        displayItem.id
    }
}

enum TimelineOverlapLayout {
    static func layoutItems(
        for displayItems: [TimelineDisplayItem],
        on day: Date,
        calendar: Calendar = .current
    ) -> [TimelineLayoutItem] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: day) else {
            return []
        }

        let visibleItems = displayItems.compactMap { item -> VisibleTimelineItem? in
            let visibleStart = max(item.startTime, dayInterval.start)
            let visibleEnd = min(item.endTime, dayInterval.end)

            guard visibleStart < visibleEnd,
                  let frame = TimelineLayout.blockFrame(
                    startTime: item.startTime,
                    endTime: item.endTime,
                    on: day,
                    calendar: calendar
                  )
            else {
                return nil
            }

            return VisibleTimelineItem(
                displayItem: item,
                visibleStartTime: visibleStart,
                visibleEndTime: visibleEnd,
                y: frame.y,
                height: frame.height
            )
        }
        .sorted {
            if $0.visibleStartTime == $1.visibleStartTime {
                return $0.visibleEndTime < $1.visibleEndTime
            }

            return $0.visibleStartTime < $1.visibleStartTime
        }

        return overlappingClusters(from: visibleItems)
            .flatMap(layoutCluster)
            .sorted {
                if $0.displayItem.startTime == $1.displayItem.startTime {
                    return $0.displayItem.endTime < $1.displayItem.endTime
                }

                return $0.displayItem.startTime < $1.displayItem.startTime
            }
    }

    private static func overlappingClusters(
        from items: [VisibleTimelineItem]
    ) -> [[VisibleTimelineItem]] {
        var clusters: [[VisibleTimelineItem]] = []
        var currentCluster: [VisibleTimelineItem] = []
        var currentClusterEnd: Date?

        for item in items {
            guard let clusterEnd = currentClusterEnd else {
                currentCluster = [item]
                currentClusterEnd = item.visibleEndTime
                continue
            }

            if item.visibleStartTime < clusterEnd {
                currentCluster.append(item)
                currentClusterEnd = max(clusterEnd, item.visibleEndTime)
            } else {
                clusters.append(currentCluster)
                currentCluster = [item]
                currentClusterEnd = item.visibleEndTime
            }
        }

        if !currentCluster.isEmpty {
            clusters.append(currentCluster)
        }

        return clusters
    }

    private static func layoutCluster(
        _ cluster: [VisibleTimelineItem]
    ) -> [TimelineLayoutItem] {
        var columnEndTimes: [Date] = []
        var assignments: [(item: VisibleTimelineItem, column: Int)] = []

        for item in cluster {
            if let availableColumn = columnEndTimes.firstIndex(where: { $0 <= item.visibleStartTime }) {
                columnEndTimes[availableColumn] = item.visibleEndTime
                assignments.append((item, availableColumn))
            } else {
                columnEndTimes.append(item.visibleEndTime)
                assignments.append((item, columnEndTimes.count - 1))
            }
        }

        let columnCount = max(columnEndTimes.count, 1)

        return assignments.map { assignment in
            TimelineLayoutItem(
                displayItem: assignment.item.displayItem,
                column: assignment.column,
                columnCount: columnCount,
                y: assignment.item.y,
                height: assignment.item.height
            )
        }
    }
}

private struct VisibleTimelineItem {
    var displayItem: TimelineDisplayItem
    var visibleStartTime: Date
    var visibleEndTime: Date
    var y: CGFloat
    var height: CGFloat
}
