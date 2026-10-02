import Foundation
import SwiftData

@MainActor
enum DayTimelineCommandInbox {
    static func execute(
        _ request: DayTimelineCommandRequest,
        in container: ModelContainer
    ) -> DayTimelineCommandResponse {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let response = DayTimelineCommandExecutor(context: context).execute(request)

        guard response.success,
              request.command == .create || request.command == .update,
              let kind = request.kind,
              let itemID = response.items.first?.id
        else {
            return response
        }

        do {
            let verificationContext = ModelContext(container)
            verificationContext.autosaveEnabled = false
            let verifiedItem = try DayTimelineCommandExecutor(
                context: verificationContext
            ).item(kind: kind, id: itemID)
            return DayTimelineCommandResponse(
                id: request.id,
                success: true,
                message: response.message,
                items: [verifiedItem],
                confirmationToken: response.confirmationToken
            )
        } catch {
            return DayTimelineCommandResponse(
                id: request.id,
                success: false,
                message: "Write verification failed: \(error)"
            )
        }
    }

    /// IDs of requests already run in this process, newest last. A request file
    /// sent again with a known ID is answered without running it twice.
    private static var completedRequestIDs: [UUID] = []
    private static let completedRequestIDLimit = 500

    /// Returns whether any request ran, so the caller can reload the stores.
    @discardableResult
    static func processPending(in container: ModelContainer) -> Bool {
        var ranCommand = false
        let manager = FileManager.default
        let root = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DayTimelineCommandBridge", isDirectory: true)
        let requests = root.appendingPathComponent("requests", isDirectory: true)
        let processing = root.appendingPathComponent("processing", isDirectory: true)
        let responses = root.appendingPathComponent("responses", isDirectory: true)
        for directory in [requests, processing, responses] {
            try? manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        // Scans run one at a time on the main actor, so anything already in
        // processing/ was claimed by a run that never finished (a crash or quit
        // mid-command). Its write may or may not have been saved, so answer it
        // instead of running it again.
        for url in (try? manager.contentsOfDirectory(at: processing, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "json" {
            if let data = try? Data(contentsOf: url),
               let request = try? decoder.decode(DayTimelineCommandRequest.self, from: data) {
                writeResponse(
                    DayTimelineCommandResponse(
                        id: request.id,
                        success: false,
                        message: "DayTimeline was interrupted while running this command. It was not retried. List the records to check whether the change was saved before sending it again."
                    ),
                    to: responses,
                    encoder: encoder
                )
            }
            try? manager.removeItem(at: url)
        }

        let now = Date.now
        for url in (try? manager.contentsOfDirectory(at: requests, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] where url.pathExtension == "json" {
            let modifiedAt = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let modifiedAt, now.timeIntervalSince(modifiedAt) > 300 {
                try? manager.removeItem(at: url)
                continue
            }

            // Claim the request with an atomic rename before running it, so no
            // later scan can pick up the same file and run it a second time.
            let claimed = processing.appendingPathComponent(url.lastPathComponent)
            guard (try? manager.moveItem(at: url, to: claimed)) != nil else { continue }

            guard let data = try? Data(contentsOf: claimed),
                  let request = try? decoder.decode(DayTimelineCommandRequest.self, from: data) else {
                try? manager.removeItem(at: claimed)
                continue
            }
            if completedRequestIDs.contains(request.id) {
                writeResponse(
                    DayTimelineCommandResponse(
                        id: request.id,
                        success: false,
                        message: "This request was already run and was not run again. Send a new request ID to repeat it."
                    ),
                    to: responses,
                    encoder: encoder
                )
                try? manager.removeItem(at: claimed)
                continue
            }
            let response = execute(request, in: container)
            ranCommand = true
            completedRequestIDs.append(request.id)
            if completedRequestIDs.count > completedRequestIDLimit {
                completedRequestIDs.removeFirst(completedRequestIDs.count - completedRequestIDLimit)
            }
            writeResponse(response, to: responses, encoder: encoder)
            try? manager.removeItem(at: claimed)
        }
        return ranCommand
    }

    private static func writeResponse(
        _ response: DayTimelineCommandResponse,
        to responses: URL,
        encoder: JSONEncoder
    ) {
        let target = responses.appendingPathComponent("\(response.id.uuidString).json")
        if let output = try? encoder.encode(response) {
            try? output.write(to: target, options: .atomic)
            return
        }
        // The command already ran, so the caller must not retry it. Send the
        // outcome without the payload that failed to encode.
        let fallback = DayTimelineCommandResponse(
            id: response.id,
            success: response.success,
            message: response.success
                ? "The command ran, but its result could not be encoded. Do not send it again."
                : response.message
        )
        if let output = try? encoder.encode(fallback) {
            try? output.write(to: target, options: .atomic)
        }
    }
}
