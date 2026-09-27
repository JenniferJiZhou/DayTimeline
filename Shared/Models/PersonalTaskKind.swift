import Foundation

enum PersonalTaskKind: String, Codable, CaseIterable, Identifiable {
    case project
    case flower
    case growth
    case lookingForward

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .project:
            "Projects"
        case .flower:
            "Flowers"
        case .growth:
            "Growth"
        case .lookingForward:
            "Looking Forward"
        }
    }

    var emptyTitle: String {
        switch self {
        case .project:
            "No projects yet"
        case .flower:
            "No flowers yet"
        case .growth:
            "No growth items yet"
        case .lookingForward:
            "Nothing here yet"
        }
    }

    var symbolName: String {
        switch self {
        case .project:
            "folder"
        case .flower:
            "camera.macro"
        case .growth:
            "leaf"
        case .lookingForward:
            "sparkles"
        }
    }
}
