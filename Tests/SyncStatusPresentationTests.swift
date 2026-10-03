import Foundation

@main
enum SyncStatusPresentationTests {
    static func main() {
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func expect(_ condition: Bool, _ message: String) {
            precondition(condition, message)
            print("PASS", message)
        }

        // CloudKit codes -> problems. A partial failure carries per-record codes,
        // and a full iCloud account wins because only the user can fix it.
        expect(SyncProblem.fromCloudKitCode(25) == .storageFull, "quotaExceeded is storage full")
        expect(SyncProblem.fromCloudKitCode(2, underlying: [25, 25, 4]) == .storageFull, "a partial failure containing quotaExceeded is storage full")
        expect(SyncProblem.fromCloudKitCode(9) == .notSignedIn, "notAuthenticated is not signed in")
        expect(SyncProblem.fromCloudKitCode(10) == .restricted, "permissionFailure is restricted")
        expect(SyncProblem.fromCloudKitCode(3) == .network && SyncProblem.fromCloudKitCode(4) == .network, "network codes are network")
        expect(SyncProblem.fromCloudKitCode(6) == .serviceUnavailable && SyncProblem.fromCloudKitCode(7) == .serviceUnavailable
               && SyncProblem.fromCloudKitCode(23) == .serviceUnavailable, "busy codes are service unavailable")
        expect(SyncProblem.fromCloudKitCode(2, underlying: [14], message: "x") == .other("x"), "unknown codes keep the message")

        // Summaries.
        let off = SyncStatusPresentation.summary(for: SyncStatusState(isCloudSyncEnabled: false))
        expect(off.title == "Sync off", "a build without iCloud says sync is off")

        let fresh = SyncStatusPresentation.summary(for: SyncStatusState(isCloudSyncEnabled: true))
        expect(fresh.tone == .waiting && fresh.date == nil, "no event yet is waiting")

        var healthy = SyncStatusState(isCloudSyncEnabled: true, account: .available,
                                      lastSuccessfulImport: t0, lastSuccessfulExport: t0.addingTimeInterval(60))
        let ok = SyncStatusPresentation.summary(for: healthy)
        expect(ok.tone == .ok && ok.date == t0.addingTimeInterval(60), "healthy sync shows the latest success")

        healthy.problem = .storageFull
        healthy.problemSince = t0.addingTimeInterval(120)
        let full = SyncStatusPresentation.summary(for: healthy)
        expect(full.tone == .error && full.title == "iCloud storage is full" && full.date == t0.addingTimeInterval(120),
               "a full account is an error with its start time, even after earlier successes")

        var signedOut = SyncStatusState(isCloudSyncEnabled: true, account: .noAccount, lastSuccessfulExport: t0)
        expect(SyncStatusPresentation.summary(for: signedOut).title == "Not signed in to iCloud", "no account outranks old successes")
        signedOut.problem = .storageFull
        expect(SyncStatusPresentation.summary(for: signedOut).title == "Not signed in to iCloud", "no account outranks a stale storage error")

        let offline = SyncStatusPresentation.summary(for: SyncStatusState(isCloudSyncEnabled: true, account: .available, problem: .network))
        expect(offline.tone == .warning, "being offline is a warning, not an error")

        print("SyncStatusPresentation tests passed")
    }
}
