import Foundation

enum CalendarViewMode: String, CaseIterable, Identifiable {
    case day = "Day"
    case week = "Week"
    case month = "Month"
    case year = "Year"
    case custom = "Custom"

    var id: Self {
        self
    }

    var broaderCalendarMode: CalendarViewMode? {
        switch self {
        case .day:
            return .week
        case .week:
            return .month
        case .month:
            return .year
        case .year, .custom:
            return nil
        }
    }

    var showsStandaloneModePicker: Bool {
        switch self {
        case .day, .week:
            return false
        case .month, .year, .custom:
            return true
        }
    }
}
