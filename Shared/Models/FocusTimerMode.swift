import Foundation

enum FocusTimerMode: String, Codable, CaseIterable, Identifiable {
    case stopwatch
    case countdown

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .stopwatch:
            "Stopwatch"
        case .countdown:
            "Countdown"
        }
    }
}

enum ActiveTimerMode: String, Codable, CaseIterable, Identifiable {
    case regular
    case focus

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .regular:
            "Regular"
        case .focus:
            "Focus"
        }
    }
}
