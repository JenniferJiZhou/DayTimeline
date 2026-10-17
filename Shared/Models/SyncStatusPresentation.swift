import Foundation

/// Why iCloud sync is not working right now, in terms a person can act on.
enum SyncProblem: Equatable, Sendable {
    case storageFull
    case notSignedIn
    case restricted
    case network
    case serviceUnavailable
    case other(String)

    /// Maps CloudKit error codes (CKError.Code raw values) to a problem. For a
    /// partial failure, pass the codes of the per-record errors as `underlying`;
    /// a full iCloud account wins over anything else because it is the one the
    /// user must fix.
    static func fromCloudKitCode(_ code: Int, underlying: [Int] = [], message: String = "") -> SyncProblem {
        let codes = [code] + underlying
        if codes.contains(25) { return .storageFull } // quotaExceeded
        if codes.contains(9) { return .notSignedIn } // notAuthenticated
        if codes.contains(10) { return .restricted } // permissionFailure
        if codes.contains(where: { [3, 4].contains($0) }) { return .network } // networkUnavailable, networkFailure
        if codes.contains(where: { [6, 7, 23].contains($0) }) { return .serviceUnavailable } // serviceUnavailable, requestRateLimited, zoneBusy
        return .other(message)
    }
}

enum SyncAccountState: Equatable, Sendable {
    case unknown
    case available
    case noAccount
    case restricted
    case temporarilyUnavailable
}

/// Everything the sync status row needs, independent of CloudKit.
struct SyncStatusState: Equatable, Sendable {
    var isCloudSyncEnabled: Bool
    var account: SyncAccountState = .unknown
    var lastSuccessfulImport: Date?
    var lastSuccessfulExport: Date?
    var problem: SyncProblem?
    var problemSince: Date?
    var isLowPowerModeEnabled = false
}

enum SyncStatusPresentation {
    enum Tone: Equatable, Sendable {
        case ok
        case waiting
        case warning
        case error
    }

    struct Summary: Equatable, Sendable {
        var tone: Tone
        var title: String
        var detail: String
        /// Shown as a relative time next to `dateLabel`, e.g. "Last synced 3 min ago".
        var date: Date?
        var dateLabel: String?
    }

    static func summary(for state: SyncStatusState) -> Summary {
        guard state.isCloudSyncEnabled else {
            return Summary(tone: .waiting, title: "Sync off", detail: "This build runs without iCloud sync.")
        }

        switch state.account {
        case .noAccount:
            return Summary(tone: .error, title: "Not signed in to iCloud",
                           detail: "Sign in to iCloud in System Settings to sync between your devices.")
        case .restricted:
            return Summary(tone: .error, title: "iCloud is restricted on this device",
                           detail: "Screen Time or a device profile is blocking iCloud for this app.")
        case .temporarilyUnavailable:
            return Summary(tone: .warning, title: "iCloud is temporarily unavailable",
                           detail: "Check that iCloud Drive is on for this account. Sync retries automatically.")
        case .unknown, .available:
            break
        }

        if let problem = state.problem {
            switch problem {
            case .storageFull:
                return Summary(tone: .error, title: "iCloud storage is full",
                               detail: "Changes on this device are not uploading. Free up iCloud storage; sync resumes on its own.",
                               date: state.problemSince, dateLabel: "Since")
            case .notSignedIn:
                return Summary(tone: .error, title: "Not signed in to iCloud",
                               detail: "Sign in to iCloud in System Settings to sync between your devices.",
                               date: state.problemSince, dateLabel: "Since")
            case .restricted:
                return Summary(tone: .error, title: "iCloud is restricted on this device",
                               detail: "Screen Time or a device profile is blocking iCloud for this app.",
                               date: state.problemSince, dateLabel: "Since")
            case .network:
                return Summary(tone: .warning, title: "Waiting for network",
                               detail: "Changes upload when this device is back online.",
                               date: state.problemSince, dateLabel: "Since")
            case .serviceUnavailable:
                return Summary(tone: .warning, title: "iCloud is busy",
                               detail: "Sync retries automatically.",
                               date: state.problemSince, dateLabel: "Since")
            case let .other(message):
                return Summary(tone: .error, title: "Sync error",
                               detail: message.isEmpty ? "iCloud reported an error. Sync retries automatically." : message,
                               date: state.problemSince, dateLabel: "Since")
            }
        }

        let latest = [state.lastSuccessfulImport, state.lastSuccessfulExport].compactMap { $0 }.max()
        if state.isLowPowerModeEnabled {
            return Summary(tone: .warning, title: "iCloud sync may be delayed",
                           detail: "Low Power Mode can postpone updates between devices. Turn it off for faster sync.",
                           date: latest, dateLabel: latest == nil ? nil : "Last synced")
        }
        guard let latest else {
            return Summary(tone: .waiting, title: "Waiting for first sync",
                           detail: "Changes upload automatically when iCloud is ready.")
        }
        return Summary(tone: .ok, title: "Up to date",
                       detail: "Changes sync automatically between your devices.",
                       date: latest, dateLabel: "Last synced")
    }
}
