import Foundation

@main
enum LifeCategoryHierarchyPolicyTests {
    static func main() {
        assert(
            LifeCategoryHierarchyPolicy.resolvedIsGroup(
                existingIsGroup: true,
                hasChildren: false
            )
        )
        assert(
            LifeCategoryHierarchyPolicy.resolvedIsGroup(
                existingIsGroup: false,
                hasChildren: true
            )
        )
        assert(
            !LifeCategoryHierarchyPolicy.resolvedIsGroup(
                existingIsGroup: false,
                hasChildren: false
            )
        )
        assert(
            !LifeCategoryHierarchyPolicy.resolvedIsArchived(
                existingIsArchived: true,
                hasActiveChildren: true
            )
        )
        assert(
            LifeCategoryHierarchyPolicy.resolvedIsArchived(
                existingIsArchived: true,
                hasActiveChildren: false
            )
        )
    }
}
