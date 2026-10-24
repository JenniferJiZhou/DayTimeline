import Foundation

/// Presentation only. Category paths remain intact for persistence and matching.
enum CategoryNameFormatting {
    static func displayName(_ storedName: String) -> String {
        let leaf = storedName.components(separatedBy: " / ").last?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return leaf.isEmpty ? storedName.trimmingCharacters(in: .whitespacesAndNewlines) : leaf
    }

    /// Shorten category-generated titles without rewriting user-authored titles.
    static func title(_ title: String, categoryName: String?) -> String {
        guard let categoryName,
              title.trimmingCharacters(in: .whitespacesAndNewlines)
                == categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        else { return title }
        return displayName(categoryName)
    }
}
