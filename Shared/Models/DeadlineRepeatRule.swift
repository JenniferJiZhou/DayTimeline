import Foundation

enum DeadlineRepeatRule: String, Codable, CaseIterable, Identifiable {
    case none
    case daily
    case weekly
    case biweekly
    case custom

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .none:
            "Does not repeat"
        case .daily:
            "Daily"
        case .weekly:
            "Weekly"
        case .biweekly:
            "Every 2 weeks"
        case .custom:
            "Custom"
        }
    }

    var isSelectable: Bool {
        true
    }

    var isRepeating: Bool {
        switch self {
        case .daily, .weekly, .biweekly, .custom:
            true
        case .none:
            false
        }
    }

    static var selectableCases: [DeadlineRepeatRule] {
        allCases.filter(\.isSelectable)
    }
}
