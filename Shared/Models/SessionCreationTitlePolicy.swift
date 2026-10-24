import Foundation

enum SessionCreationTitlePolicy {
    static func resolvedTitle(enteredTitle: String, categoryName: String?) -> String {
        let trimmedTitle = enteredTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty
            ? categoryName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            : trimmedTitle
    }

    static func placeholder(
        enteredTitle: String,
        categoryName: String?,
        isTitleFocused: Bool
    ) -> String? {
        guard !isTitleFocused,
              enteredTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let suggestion = resolvedTitle(enteredTitle: "", categoryName: categoryName)
        return suggestion.isEmpty ? "Title" : CategoryNameFormatting.displayName(suggestion)
    }
}
