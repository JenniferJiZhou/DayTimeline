import Foundation

enum CustomRepeatUnit: String, Codable, CaseIterable, Identifiable {
    case day
    case week
    case month
    case year

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .day:
            "Day"
        case .week:
            "Week"
        case .month:
            "Month"
        case .year:
            "Year"
        }
    }

    func label(for interval: Int) -> String {
        switch self {
        case .day:
            interval == 1 ? "day" : "days"
        case .week:
            interval == 1 ? "week" : "weeks"
        case .month:
            interval == 1 ? "month" : "months"
        case .year:
            interval == 1 ? "year" : "years"
        }
    }
}
