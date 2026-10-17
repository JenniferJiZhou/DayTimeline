import Foundation

@main
enum SessionCreationTitlePolicyTests {
    static func main() {
        var failures = 0
        var checks = 0

        func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
            checks += 1
            guard actual == expected else {
                failures += 1
                print("FAIL: \(name): expected \(expected), got \(actual)")
                return
            }
        }

        // Removing the blank-title fallback would block creating an unnamed session.
        let resolutionCases: [(String, String?, String, String)] = [
            ("", "Health", "Health", "empty title saves selected category"),
            (" \n\t ", "Work / Research", "Work / Research", "whitespace title saves the selected category label"),
            ("", "  Reading  ", "Reading", "fallback excludes surrounding category whitespace"),
            ("  Literature review \n", "Research", "Literature review", "typed title is trimmed and preserved"),
            ("Literature review", "Personal", "Literature review", "category changes preserve typed title"),
            ("Prepare proposal", "Work / Research", "Prepare proposal", "linked-item autofilled title is preserved"),
            ("Prepare proposal", "Personal", "Prepare proposal", "category changes preserve linked-item autofilled title"),
            ("", nil, "", "missing category provides no savable fallback"),
            ("\t", " \n", "", "blank category provides no savable fallback")
        ]

        for (enteredTitle, categoryName, expected, name) in resolutionCases {
            expectEqual(
                SessionCreationTitlePolicy.resolvedTitle(
                    enteredTitle: enteredTitle,
                    categoryName: categoryName
                ),
                expected,
                name
            )
        }

        // Ignoring focus or whitespace would expose a suggestion while typing or lose it after blur.
        let placeholderCases: [(String, String?, Bool, String?, String)] = [
            ("", "Health", false, "Health", "unfocused empty field suggests selected category"),
            (" \n\t", "Work / Research", false, "Work / Research", "unfocused whitespace field suggests selected category label"),
            ("", "Health", true, nil, "focus hides category suggestion"),
            (" \n\t", "Health", true, nil, "focus hides suggestion for whitespace input"),
            ("", "Health", false, "Health", "blur restores category suggestion"),
            ("", "Work / Reading", false, "Work / Reading", "first category determines fallback"),
            ("", "Work / Writing", false, "Work / Writing", "changed category updates fallback"),
            ("User title", "Health", false, nil, "typed title hides suggestion after blur"),
            ("Prepare proposal", "Work / Research", false, nil, "linked title hides suggestion"),
            ("", nil, false, "Title", "missing category retains generic title hint"),
            ("", " \n", false, "Title", "blank category retains generic title hint")
        ]

        for (enteredTitle, categoryName, isTitleFocused, expected, name) in placeholderCases {
            expectEqual(
                SessionCreationTitlePolicy.placeholder(
                    enteredTitle: enteredTitle,
                    categoryName: categoryName,
                    isTitleFocused: isTitleFocused
                ),
                expected,
                name
            )
        }

        guard failures == 0 else {
            print("SessionCreationTitlePolicyTests: \(failures) of \(checks) checks failed")
            exit(1)
        }
        print("SessionCreationTitlePolicyTests: \(checks) checks passed")
    }
}
