import Foundation

enum FocusTimerCompletionPolicy {
    static func originKey(
        sharedSessionID: String?,
        localTimerID: String,
        segmentIndex: Int
    ) -> String {
        let sourceID = sharedSessionID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedID = sourceID.flatMap { $0.isEmpty ? nil : $0 } ?? localTimerID
        return "focusTimer:\(resolvedID):\(segmentIndex)"
    }

    static func shouldInsert(
        originKey: String,
        existingOriginKeys: Set<String>
    ) -> Bool {
        !existingOriginKeys.contains(originKey)
    }
}
