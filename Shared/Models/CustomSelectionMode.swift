import Foundation

enum CustomSelectionMode: String, CaseIterable, Identifiable {
    case dates = "Choose by Date"
    case weeks = "Choose by Week"

    var id: Self {
        self
    }

    var maximumSelectionCount: Int {
        switch self {
        case .dates:
            10
        case .weeks:
            8
        }
    }
}
