import Foundation

struct LifeCategory: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var symbolName: String
    var colorName: String
    var sortOrder: Int
    var parentColorName: String? = nil

    var displayName: String { CategoryNameFormatting.displayName(name) }
}

enum LifeCategoryHierarchyPolicy {
    static func resolvedIsGroup(
        existingIsGroup: Bool,
        hasChildren: Bool
    ) -> Bool {
        existingIsGroup || hasChildren
    }

    static func resolvedIsArchived(
        existingIsArchived: Bool,
        hasActiveChildren: Bool
    ) -> Bool {
        existingIsArchived && !hasActiveChildren
    }
}
