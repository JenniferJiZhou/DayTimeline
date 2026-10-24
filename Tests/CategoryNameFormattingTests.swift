import Foundation

@main
enum CategoryNameFormattingTests {
    static func main() throws {
        let cases = [
            ("Study / DSA2102", "DSA2102"),
            ("Life / 运动", "运动"),
            ("Life / Exercise / Running", "Running"),
            ("Study", "Study"),
            ("Read/Write", "Read/Write"),
            ("  Study / DSA2102  ", "DSA2102"),
            ("Study / ", "Study /"),
            ("", ""),
        ]
        for (stored, expected) in cases {
            precondition(CategoryNameFormatting.displayName(stored) == expected, stored)
        }

        let category = LifeCategory(id: UUID(), name: "Study / DSA2102", symbolName: "book", colorName: "blue", sortOrder: 0)
        precondition(category.displayName == "DSA2102")
        let reloaded = try JSONDecoder().decode(LifeCategory.self, from: JSONEncoder().encode(category))
        precondition(reloaded.name == "Study / DSA2102", "Display shortening must not change stored names")
        let deadlineCategory = DeadlineCategory(id: UUID(), name: "Study / DSA2102", symbolName: "book", colorName: "blue", sortOrder: 0, parentCategoryId: UUID())
        precondition(deadlineCategory.displayName == "DSA2102")
        let reloadedDeadline = try JSONDecoder().decode(DeadlineCategory.self, from: JSONEncoder().encode(deadlineCategory))
        precondition(reloadedDeadline.name == "Study / DSA2102")

        precondition(CategoryNameFormatting.title("Study / DSA2102", categoryName: category.name) == "DSA2102")
        precondition(CategoryNameFormatting.title("  Study / DSA2102  ", categoryName: category.name) == "DSA2102")
        precondition(CategoryNameFormatting.title("Read / Review lecture", categoryName: category.name) == "Read / Review lecture")
        precondition(CategoryNameFormatting.title("Study / DSA2102", categoryName: nil) == "Study / DSA2102")
        precondition(SessionCreationTitlePolicy.placeholder(enteredTitle: "", categoryName: category.name, isTitleFocused: false) == "DSA2102")
        precondition(SessionCreationTitlePolicy.resolvedTitle(enteredTitle: "", categoryName: category.name) == "Study / DSA2102")
        print("PASS: leaf-only category display, preserved custom titles and unchanged stored paths")
    }
}
