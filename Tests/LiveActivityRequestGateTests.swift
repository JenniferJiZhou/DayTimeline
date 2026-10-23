import Foundation

@main
enum LiveActivityRequestGateTests {
    private enum RequestError: Error { case visibility }

    static func main() {
        let selected = CommandLine.arguments.dropFirst().first
        if selected == nil || selected == "background" {
            var requests = 0
            let activity = LiveActivityRequestGate.attempt(isApplicationActive: false) {
                requests += 1
                return "activity"
            } onFailure: { _ in
                preconditionFailure("Deferral must not be treated as a system failure")
            }
            precondition(activity == nil && requests == 0,
                         "A background sync must defer Live Activity creation")
            print("PASS: background delivery defers creation")
        }
        if selected == nil || selected == "visibility" {
            // ActivityKit is an external system service. Reproduce its observed
            // foreground-to-background race by throwing at that boundary.
            var reportedFailure = false
            let activity: String? = LiveActivityRequestGate.attempt(isApplicationActive: true) {
                throw RequestError.visibility
            } onFailure: { error in
                reportedFailure = (error as? RequestError) == .visibility
            }
            precondition(activity == nil && reportedFailure,
                         "A system visibility refusal must return control to the app")
            print("PASS: a visibility refusal leaves the app running")
        }
        if selected == nil || selected == "foreground" {
            let activity = LiveActivityRequestGate.attempt(isApplicationActive: true) {
                "created activity"
            } onFailure: { _ in
                preconditionFailure("Successful creation must not report a failure")
            }
            precondition(activity == "created activity",
                         "Returning to the foreground must allow creation")
            print("PASS: foreground retry creates an activity")
        }
    }
}
