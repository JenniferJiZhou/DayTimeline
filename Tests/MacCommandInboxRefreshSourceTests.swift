import Foundation

// Plugin commands reach the Mac app only through the inbox timer, and they save
// through their own ModelContext. The timer must therefore reload both stores
// after it runs a command, or the screens keep showing old data until something
// else reloads them.
@main
enum MacCommandInboxRefreshSourceTests {
    static func main() throws {
        let inbox = try String(contentsOfFile: "Shared/Automation/DayTimelineCommandInbox.swift", encoding: .utf8)
        let monitor = try String(contentsOfFile: "Shared/Utils/MacLaunchAtLogin.swift", encoding: .utf8)
        let app = try String(contentsOfFile: "DayTimelineApp.swift", encoding: .utf8)

        precondition(inbox.contains("static func processPending(in container: ModelContainer) -> Bool"),
                     "processPending must report whether it ran a command")
        precondition(inbox.contains("ranCommand = true"), "processPending must flag every executed request")
        precondition(monitor.contains("if DayTimelineCommandInbox.processPending(in: modelContainer) {"),
                     "the inbox timer must check whether a command ran")
        precondition(monitor.contains("MacCommandInboxMonitor.onCommandsProcessed?()"),
                     "the inbox timer must reload the stores after a command")
        let hook = app.range(of: "MacCommandInboxMonitor.onCommandsProcessed = {").map { app[$0.upperBound...] } ?? ""
        precondition(hook.contains("refreshFromPersistentStore()") && hook.contains(".refresh()"),
                     "the app must reload both stores when the inbox ran a command")
        print("ok")
    }
}
