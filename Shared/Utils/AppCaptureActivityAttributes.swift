#if os(iOS)
import ActivityKit
import Foundation

struct AppCaptureActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var displayStartDate: Date
    }

    var templateID: String
    var title: String
    var categoryName: String
    var symbolName: String
    var accentColorName: String
}
#endif
