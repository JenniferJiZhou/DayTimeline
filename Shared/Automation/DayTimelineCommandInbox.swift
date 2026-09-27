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

    static func processPending(in container: ModelContainer) {
        let manager = FileManager.default
        let root = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DayTimelineCommandBridge", isDirectory: true)
        let requests = root.appendingPathComponent("requests", isDirectory: true)
        let responses = root.appendingPathComponent("responses", isDirectory: true)
        try? manager.createDirectory(at: requests, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? manager.createDirectory(at: responses, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let now = Date.now
        for url in (try? manager.contentsOfDirectory(at: requests, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] where url.pathExtension == "json" {
            let modifiedAt = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let modifiedAt, now.timeIntervalSince(modifiedAt) > 300 {
                try? manager.removeItem(at: url)
                continue
            }
            guard let data = try? Data(contentsOf: url),
                  let request = try? decoder.decode(DayTimelineCommandRequest.self, from: data) else {
                try? manager.removeItem(at: url)
                continue
            }
            let response = execute(request, in: container)
            if let output = try? encoder.encode(response) {
                let target = responses.appendingPathComponent("\(request.id.uuidString).json")
                try? output.write(to: target, options: .atomic)
                try? manager.removeItem(at: url)
            }
        }
    }
}
