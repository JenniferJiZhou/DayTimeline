import Foundation

// Week pages bake the linked personal task's colour, icon and title into the
// cached working set. Personal-task edits never touch CalendarStore, so the week
// view must rebuild its pages itself whenever a field the badge reads changes,
// and the signature it watches must cover every field the resolver reads.
@main
enum WeekPersonalTaskRefreshSourceTests {
    static func main() throws {
        let week = try String(contentsOfFile: "Views/WeekTimelineView.swift", encoding: .utf8)
        let chooser = try String(contentsOfFile: "Views/LinkTaskProjectChooserView.swift", encoding: .utf8)
        let models = try String(contentsOfFile: "Shared/Persistence/PersistentModels.swift", encoding: .utf8)

        func section(_ text: String, from start: String, to end: String) -> String {
            guard let s = text.range(of: start),
                  let e = text.range(of: end, range: s.upperBound..<text.endIndex)
            else { fatalError("missing section \(start)") }
            return String(text[s.upperBound..<e.lowerBound])
        }
        func matches(_ pattern: String, in text: String) -> Set<String> {
            let regex = try! NSRegularExpression(pattern: pattern)
            let range = NSRange(text.startIndex..., in: text)
            return Set(regex.matches(in: text, range: range).map {
                String(text[Range($0.range(at: 1), in: text)!])
            })
        }

        let observer = section(week, from: ".onChange(of: personalTaskLinkSignature)", to: ".sheet(")
        precondition(observer.contains("refreshCircularWorkingSet()"),
                     "a personal-task signature change must rebuild the week working set")

        let resolver = section(chooser, from: "enum LinkedTaskDisplayResolver {", to: "\n}\n")
        let modelFields = matches(#"(?m)^\s+var ([a-zA-Z]+)"#, in: section(models, from: "final class PersistedPersonalTaskItem", to: "\n    init("))
        let readFields = matches(#"(?:personalTask\??|\$0)\.([a-zA-Z]+)"#, in: resolver).intersection(modelFields)
        let signatureFields = matches(#"= item\.([a-zA-Z]+)"#, in: section(week, from: "struct PersonalTaskLinkSignature", to: "\n}\n"))
        precondition(!readFields.isEmpty, "the resolver should read personal-task fields")
        precondition(readFields.isSubset(of: signatureFields),
                     "PersonalTaskLinkSignature misses fields the resolver reads: \(readFields.subtracting(signatureFields).sorted())")
        print("ok: signature covers \(readFields.sorted())")
    }
}
