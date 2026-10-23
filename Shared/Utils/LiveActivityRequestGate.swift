/// Keeps the system request boundary independent of ActivityKit for regression
/// tests. The caller decides foreground eligibility immediately before request.
enum LiveActivityRequestGate {
    @discardableResult
    static func attempt<Output>(
        isApplicationActive: Bool,
        request: () throws -> Output,
        onFailure: (Error) -> Void
    ) -> Output? {
        guard isApplicationActive else { return nil }
        do {
            return try request()
        } catch {
            // Visibility can change after the foreground check. A refused
            // optional presentation must not terminate the timer or the app.
            onFailure(error)
            return nil
        }
    }
}
