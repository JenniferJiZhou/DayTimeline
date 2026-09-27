#if os(iOS)
import ActivityKit
import Foundation

@MainActor
enum AppCaptureLiveActivityManager {
    private static let foregroundRelevanceScore: Double = 100
    private static let backgroundRelevanceScore: Double = 10

    static func start(
        templateID: UUID,
        title: String,
        categoryName: String,
        symbolName: String,
        accentColorName: String,
        at startDate: Date
    ) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return
        }

        let templateIDValue = templateID.uuidString
        let matchingActivity = Activity<AppCaptureActivityAttributes>.activities.first {
            $0.attributes.templateID == templateIDValue
                && $0.attributes.title == title
        }

        for activity in Activity<AppCaptureActivityAttributes>.activities
        where activity.id != matchingActivity?.id {
            let backgroundContent = ActivityContent(
                state: activity.content.state,
                staleDate: activity.content.staleDate,
                relevanceScore: backgroundRelevanceScore
            )
            await activity.update(backgroundContent)
        }

        let content = ActivityContent(
            state: AppCaptureActivityAttributes.ContentState(
                displayStartDate: startDate
            ),
            staleDate: nil,
            relevanceScore: foregroundRelevanceScore
        )

        if let matchingActivity {
            await matchingActivity.update(content)
            return
        }

        let attributes = AppCaptureActivityAttributes(
            templateID: templateIDValue,
            title: title,
            categoryName: categoryName,
            symbolName: symbolName,
            accentColorName: accentColorName
        )

        do {
            _ = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
        } catch {
            assertionFailure("Unable to start App Capture Live Activity: \(error)")
        }
    }

    static func end(templateID: UUID) async {
        let templateIDValue = templateID.uuidString
        for activity in Activity<AppCaptureActivityAttributes>.activities
        where activity.attributes.templateID == templateIDValue {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func endAll() async {
        for activity in Activity<AppCaptureActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
#endif
