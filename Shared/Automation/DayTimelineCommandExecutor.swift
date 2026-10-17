import Foundation
import SwiftData

@MainActor
final class DayTimelineCommandExecutor {
    private let context: ModelContext
    private let approvals: DayTimelineDeletionApprovals
    private let scopedApprovals: DayTimelineScopedDeletionApprovals
    init(
        context: ModelContext,
        approvals: DayTimelineDeletionApprovals = .shared,
        scopedApprovals: DayTimelineScopedDeletionApprovals = .shared
    ) {
        self.context = context
        self.approvals = approvals
        self.scopedApprovals = scopedApprovals
    }

    func execute(_ request: DayTimelineCommandRequest) -> DayTimelineCommandResponse {
        do {
            try DayTimelineCommandValidator.validate(request)
            switch request.command {
            case .list: return response(request, items: list(kind: request.kind))
            case .create: return response(request, items: [try create(request)])
            case .update: return response(request, items: [try update(request)])
            case .prepareDelete:
                let item = try find(kind: request.kind!, id: request.itemID!)
                let token = approvals.prepare(kind: request.kind!, itemID: request.itemID!)
                return DayTimelineCommandResponse(id: request.id, success: true, message: "Confirm deletion of \(item.title)", items: [item], confirmationToken: token)
            case .confirmDelete:
                guard let token = request.confirmationToken,
                      approvals.consume(token: token, kind: request.kind!, itemID: request.itemID!) else {
                    throw DayTimelineCommandError.confirmationRequired
                }
                try delete(kind: request.kind!, id: request.itemID!)
                return response(request, message: "Deleted")
            case .listCategories:
                return categoryResponse(request, categories: listCategories(request))
            case .createCategory:
                return categoryResponse(request, categories: [try createCategory(request)])
            case .updateCategory:
                return categoryResponse(request, categories: [try updateCategory(request)])
            case .prepareDeleteCategory:
                return try prepareDeleteCategory(request)
            case .confirmDeleteCategory:
                try confirmDeleteCategory(request)
                return response(request, message: "Category archived")
            case .listPlanOccurrences:
                return response(request, items: try listPlanOccurrences(request))
            case .prepareDeletePlanOccurrence:
                return try prepareDeletePlanOccurrence(request)
            case .confirmDeletePlanOccurrence:
                return response(
                    request,
                    message: "Occurrence excluded",
                    items: [try confirmDeletePlanOccurrence(request)]
                )
            case .endPlanSeriesFrom:
                return response(
                    request,
                    message: "Series ended from cutoff date",
                    items: [try endPlanSeriesFrom(request)]
                )
            case .getFocus: return response(request, items: list(kind: .focus))
            case .startFocus: return response(request, items: [try startFocus(request)])
            case .pauseFocus: return response(request, items: [try changeFocus(.pause)])
            case .resumeFocus: return response(request, items: [try changeFocus(.resume)])
            case .finishFocus: return response(request, items: [try changeFocus(.finish)])
            }
        } catch {
            return DayTimelineCommandResponse(id: request.id, success: false, message: String(describing: error))
        }
    }

    func item(kind: DayTimelineItemKind, id: String) throws -> DayTimelineCommandItem {
        try find(kind: kind, id: id)
    }

    private func response(_ request: DayTimelineCommandRequest, message: String = "OK", items: [DayTimelineCommandItem] = []) -> DayTimelineCommandResponse {
        DayTimelineCommandResponse(id: request.id, success: true, message: message, items: items)
    }

    private func categoryResponse(
        _ request: DayTimelineCommandRequest,
        message: String = "OK",
        categories: [DayTimelineCommandCategory]
    ) -> DayTimelineCommandResponse {
        DayTimelineCommandResponse(
            id: request.id,
            success: true,
            message: message,
            categories: categories
        )
    }

    private func list(kind: DayTimelineItemKind?) -> [DayTimelineCommandItem] {
        let kinds = kind.map { [$0] } ?? DayTimelineItemKind.allCases
        var result: [DayTimelineCommandItem] = []
        if kinds.contains(.plan) { result += fetch(PersistedScheduledEvent.self).map(scheduledItem) }
        if kinds.contains(.actual) { result += fetch(PersistedActualSession.self).map(actualItem) }
        if kinds.contains(.ddl) { result += fetch(PersistedDeadlineItem.self).map(deadlineItem) }
        if kinds.contains(.personalTask) { result += fetch(PersistedPersonalTaskItem.self).map { item($0.idValue, .personalTask, $0.title, nil, nil, $0.targetDate, $0.isCompleted ? "completed" : "open") } }
        if kinds.contains(.tinyTask) { result += fetch(PersistedTinyTaskItem.self).filter { !$0.isArchived }.map(memoItem) }
        if kinds.contains(.focus) { result += fetch(PersistedSharedFocusSession.self).sorted { $0.updatedAt > $1.updatedAt }.prefix(1).map { item($0.idValue, .focus, $0.title, $0.startedAt, $0.completedAt, nil, $0.stateRawValue) } }
        return result
    }

    private func create(_ request: DayTimelineCommandRequest) throws -> DayTimelineCommandItem {
        let title = request.title!.trimmingCharacters(in: .whitespacesAndNewlines)
        switch request.kind! {
        case .plan:
            let requestedStart = date(request.start)
            let requestedEnd = date(request.end)
            let range = request.isAllDay == true
                ? DayTimelineAllDayPolicy.normalizedRange(start: requestedStart, end: requestedEnd)
                : (requestedStart, requestedEnd)
            let value = PersistedScheduledEvent(
                title: title,
                categoryId: try lifeCategory(request.categoryName).id,
                startTime: range.0,
                endTime: range.1,
                isAllDay: request.isAllDay ?? false,
                note: request.note
            )
            context.insert(value); try context.save(); return scheduledItem(value)
        case .actual:
            let value = PersistedActualSession(title: title, categoryId: try lifeCategory(request.categoryName).id, startTime: date(request.start), endTime: date(request.end), note: request.note, originRawValue: "codex")
            context.insert(value); try context.save(); return item(value.id, .actual, title, value.startTime, value.endTime, nil, nil)
        case .ddl:
            let category = try deadlineAssignment(request.categoryName)
            let value = PersistedDeadlineItem(title: title, dueDate: date(request.due), categoryId: category.id, note: request.note ?? "", isCompleted: false, createdAt: .now)
            context.insert(value); try context.save(); return deadlineItem(value)
        case .personalTask:
            let value = PersistedPersonalTaskItem(kindRawValue: request.taskKind ?? PersonalTaskKind.project.rawValue, title: title, note: request.note ?? "", targetDate: DayTimelineCommandValidator.date(request.due), sortOrder: Date.now.timeIntervalSinceReferenceDate)
            context.insert(value); try context.save(); return item(value.idValue, .personalTask, title, nil, nil, value.targetDate, "open")
        case .tinyTask:
            let id = UUID()
            let targetDate = normalizedMemoDate(parsed(request.targetDate ?? request.due))
            let rangeStartDate = normalizedMemoDate(parsed(request.rangeStartDate))
            let remindAt = parsed(request.remindAt)
            let isCompleted = request.isCompleted ?? false
            let reminderIdentifier = isCompleted ? nil : DayTimelineMemoCommandPolicy.reminderIdentifier(id: id, remindAt: remindAt)
            let value = PersistedTinyTaskItem(
                id: id,
                title: title,
                targetDate: targetDate,
                rangeStartDate: rangeStartDate,
                targetTime: normalizedMemoTime(parsed(request.targetTime), on: targetDate),
                rangeStartTime: normalizedMemoTime(parsed(request.rangeStartTime), on: rangeStartDate),
                remindAt: remindAt,
                reminderNotificationIdentifier: reminderIdentifier,
                isHighImportance: request.isHighImportance ?? false,
                completedAt: isCompleted ? .now : nil,
                sortOrder: Int(Date.now.timeIntervalSinceReferenceDate)
            )
            context.insert(value)
            try context.save()
            scheduleMemoReminderIfNeeded(value)
            return memoItem(value)
        case .focus: return try startFocus(request)
        }
    }

    private func update(_ request: DayTimelineCommandRequest) throws -> DayTimelineCommandItem {
        let id = request.itemID!
        switch request.kind! {
        case .plan:
            guard let value = fetch(PersistedScheduledEvent.self).first(where: { $0.id.uuidString == id }) else { throw DayTimelineCommandError.notFound }
            let newStart = try requestedDate(request.start) ?? value.startTime
            let newEnd = try requestedDate(request.end) ?? value.endTime
            var resolvedStart = newStart
            var resolvedEnd = newEnd
            let allDay = request.isAllDay ?? value.isAllDay
            if allDay {
                let range = DayTimelineAllDayPolicy.normalizedRange(start: newStart, end: newEnd)
                resolvedStart = range.start
                resolvedEnd = range.end
            }
            guard resolvedEnd > resolvedStart else { throw DayTimelineCommandError.invalidTimeRange }
            if let title = request.title { value.title = title }
            if let categoryName = request.categoryName { value.categoryId = try lifeCategory(categoryName).id }
            value.startTime = resolvedStart
            value.endTime = resolvedEnd
            value.isAllDay = allDay
            if let note = request.note { value.note = note }
        case .actual:
            guard let value = fetch(PersistedActualSession.self).first(where: { $0.id.uuidString == id }) else { throw DayTimelineCommandError.notFound }
            let newStart = try requestedDate(request.start) ?? value.startTime
            let newEnd = try requestedDate(request.end) ?? value.endTime
            guard newEnd > newStart else { throw DayTimelineCommandError.invalidTimeRange }
            if let title = request.title { value.title = title }
            if let categoryName = request.categoryName { value.categoryId = try lifeCategory(categoryName).id }
            value.startTime = newStart
            value.endTime = newEnd
            if let note = request.note { value.note = note }
        case .ddl:
            guard let value = fetch(PersistedDeadlineItem.self).first(where: { $0.id.uuidString == id }) else { throw DayTimelineCommandError.notFound }
            if let title = request.title { value.title = title }
            if let categoryName = request.categoryName { value.categoryId = try deadlineAssignment(categoryName).id }
            if request.due != nil { value.dueDate = date(request.due) }
            if let note = request.note { value.note = note }
        case .personalTask:
            guard let value = fetch(PersistedPersonalTaskItem.self).first(where: { $0.idValue == id }) else { throw DayTimelineCommandError.notFound }
            if let title = request.title { value.title = title }; if request.due != nil { value.targetDate = date(request.due) }; if let note = request.note { value.note = note }; value.updatedAt = .now
        case .tinyTask:
            guard let value = fetch(PersistedTinyTaskItem.self).first(where: { $0.id.uuidString == id }) else { throw DayTimelineCommandError.notFound }
            cancelMemoReminderIfNeeded(value.reminderNotificationIdentifier)
            if let title = request.title { value.title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
            if request.targetDate != nil || request.due != nil {
                value.targetDate = normalizedMemoDate(parsed(request.targetDate ?? request.due))
            }
            if request.rangeStartDate != nil {
                value.rangeStartDate = normalizedMemoDate(parsed(request.rangeStartDate))
            }
            if request.targetTime != nil {
                value.targetTime = normalizedMemoTime(parsed(request.targetTime), on: value.targetDate)
            } else if request.targetDate != nil || request.due != nil {
                value.targetTime = normalizedMemoTime(value.targetTime, on: value.targetDate)
            }
            if request.rangeStartTime != nil {
                value.rangeStartTime = normalizedMemoTime(parsed(request.rangeStartTime), on: value.rangeStartDate)
            } else if request.rangeStartDate != nil {
                value.rangeStartTime = normalizedMemoTime(value.rangeStartTime, on: value.rangeStartDate)
            }
            if request.remindAt != nil { value.remindAt = parsed(request.remindAt) }
            if let isHighImportance = request.isHighImportance { value.isHighImportance = isHighImportance }
            if let isCompleted = request.isCompleted {
                value.completedAt = isCompleted ? (value.completedAt ?? .now) : nil
            }
            value.reminderNotificationIdentifier = value.completedAt == nil
                ? DayTimelineMemoCommandPolicy.reminderIdentifier(id: value.id, remindAt: value.remindAt)
                : nil
        case .focus: throw DayTimelineCommandError.unsupported
        }
        try context.save()
        if request.kind == .tinyTask,
           let memo = fetch(PersistedTinyTaskItem.self).first(where: { $0.id.uuidString == id }) {
            scheduleMemoReminderIfNeeded(memo)
        }
        return try find(kind: request.kind!, id: id)
    }

    private func delete(kind: DayTimelineItemKind, id: String) throws {
        switch kind {
        case .plan: guard let v = fetch(PersistedScheduledEvent.self).first(where: {$0.id.uuidString == id}) else {throw DayTimelineCommandError.notFound}; context.delete(v)
        case .actual: guard let v = fetch(PersistedActualSession.self).first(where: {$0.id.uuidString == id}) else {throw DayTimelineCommandError.notFound}; context.delete(v)
        case .ddl: guard let v = fetch(PersistedDeadlineItem.self).first(where: {$0.id.uuidString == id}) else {throw DayTimelineCommandError.notFound}; context.delete(v)
        case .personalTask: guard let v = fetch(PersistedPersonalTaskItem.self).first(where: {$0.idValue == id}) else {throw DayTimelineCommandError.notFound}; context.delete(v)
        case .tinyTask:
            guard let v = fetch(PersistedTinyTaskItem.self).first(where: {$0.id.uuidString == id && !$0.isArchived}) else {throw DayTimelineCommandError.notFound}
            cancelMemoReminderIfNeeded(v.reminderNotificationIdentifier)
            v.reminderNotificationIdentifier = nil
            v.isArchived = true
        case .focus: throw DayTimelineCommandError.unsupported
        }
        try context.save()
    }

    private func listCategories(_ request: DayTimelineCommandRequest) -> [DayTimelineCommandCategory] {
        let domains = request.categoryDomain.map { [$0] } ?? DayTimelineCategoryDomain.allCases
        let includeArchived = request.includeArchived ?? false
        var result: [DayTimelineCommandCategory] = []

        if domains.contains(.life) {
            let categories = fetch(PersistedLifeCategory.self)
            result += categories
                .filter { includeArchived || !$0.isArchived }
                .map { lifeCategoryItem($0, in: categories) }
        }
        if domains.contains(.deadline) {
            let categories = fetch(PersistedDeadlineCategory.self)
            result += categories
                .filter { includeArchived || !$0.isArchived }
                .map { deadlineCategoryItem($0, in: categories) }
        }

        return result.sorted {
            if $0.domain == $1.domain {
                if $0.sortOrder == $1.sortOrder { return $0.displayName < $1.displayName }
                return $0.sortOrder < $1.sortOrder
            }
            return $0.domain.rawValue < $1.domain.rawValue
        }
    }

    private func createCategory(_ request: DayTimelineCommandRequest) throws -> DayTimelineCommandCategory {
        let name = request.name!.trimmingCharacters(in: .whitespacesAndNewlines)
        switch request.categoryDomain! {
        case .life:
            let categories = fetch(PersistedLifeCategory.self)
            let parentID = try resolvedUUID(request.parentCategoryID)
            let parent = try validatedLifeParent(parentID, categories: categories, excluding: nil)
            try rejectDuplicateLifeCategory(name: name, parentID: parentID, categories: categories, excluding: nil)
            let value = PersistedLifeCategory(
                name: name,
                symbolName: request.symbolName ?? "circle",
                colorName: request.colorName ?? "blue",
                parentId: parentID,
                sortOrder: request.sortOrder ?? nextSortOrder(categories, parentID: parentID),
                isGroup: request.isGroup ?? false,
                isTaskCategory: request.isTaskCategory ?? false
            )
            if let parent { parent.isGroup = true; parent.updatedAt = .now }
            context.insert(value)
            try context.save()
            return lifeCategoryItem(value, in: categories + [value])
        case .deadline:
            let categories = fetch(PersistedDeadlineCategory.self)
            let parentID = try resolvedUUID(request.parentCategoryID)
            let parent = try validatedDeadlineParent(parentID, categories: categories, excluding: nil)
            try rejectDuplicateDeadlineCategory(name: name, parentID: parentID, categories: categories, excluding: nil)
            let value = PersistedDeadlineCategory(
                name: name,
                symbolName: request.symbolName ?? "circle",
                colorName: request.colorName ?? "blue",
                sortOrder: request.sortOrder ?? nextSortOrder(categories, parentID: parentID),
                parentId: parentID,
                isGroup: request.isGroup ?? false
            )
            if let parent { parent.isGroup = true; parent.updatedAt = .now }
            context.insert(value)
            try context.save()
            return deadlineCategoryItem(value, in: categories + [value])
        }
    }

    private func updateCategory(_ request: DayTimelineCommandRequest) throws -> DayTimelineCommandCategory {
        guard let id = UUID(uuidString: request.itemID!) else {
            throw DayTimelineCommandError.notFound
        }
        switch request.categoryDomain! {
        case .life:
            let categories = fetch(PersistedLifeCategory.self)
            guard let value = categories.first(where: { $0.id == id }) else {
                throw DayTimelineCommandError.notFound
            }
            let parentID = try updatedParentID(
                current: value.parentId,
                requested: request.parentCategoryID,
                clear: request.clearParent
            )
            _ = try validatedLifeParent(parentID, categories: categories, excluding: id)
            let name = request.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? value.name
            guard !name.isEmpty else { throw DayTimelineCommandError.missingName }
            try rejectDuplicateLifeCategory(name: name, parentID: parentID, categories: categories, excluding: id)
            if request.isGroup == false,
               categories.contains(where: { !$0.isArchived && $0.parentId == id }) {
                throw DayTimelineCommandError.categoryHasChildren
            }
            value.name = name
            value.parentId = parentID
            if let symbolName = request.symbolName { value.symbolName = symbolName }
            if let colorName = request.colorName { value.colorName = colorName }
            if let sortOrder = request.sortOrder { value.sortOrder = sortOrder }
            if let isGroup = request.isGroup { value.isGroup = isGroup }
            if let isTaskCategory = request.isTaskCategory { value.isTaskCategory = isTaskCategory }
            value.updatedAt = .now
            try context.save()
            return lifeCategoryItem(value, in: categories)
        case .deadline:
            let categories = fetch(PersistedDeadlineCategory.self)
            guard let value = categories.first(where: { $0.id == id }) else {
                throw DayTimelineCommandError.notFound
            }
            let parentID = try updatedParentID(
                current: value.parentId,
                requested: request.parentCategoryID,
                clear: request.clearParent
            )
            _ = try validatedDeadlineParent(parentID, categories: categories, excluding: id)
            let name = request.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? value.name
            guard !name.isEmpty else { throw DayTimelineCommandError.missingName }
            try rejectDuplicateDeadlineCategory(name: name, parentID: parentID, categories: categories, excluding: id)
            if request.isGroup == false,
               categories.contains(where: { !$0.isArchived && $0.parentId == id }) {
                throw DayTimelineCommandError.categoryHasChildren
            }
            value.name = name
            value.parentId = parentID
            if let symbolName = request.symbolName { value.symbolName = symbolName }
            if let colorName = request.colorName { value.colorName = colorName }
            if let sortOrder = request.sortOrder { value.sortOrder = sortOrder }
            if let isGroup = request.isGroup { value.isGroup = isGroup }
            value.updatedAt = .now
            try context.save()
            return deadlineCategoryItem(value, in: categories)
        }
    }

    private func prepareDeleteCategory(_ request: DayTimelineCommandRequest) throws -> DayTimelineCommandResponse {
        let category = try category(domain: request.categoryDomain!, id: request.itemID!)
        try ensureCategoryHasNoActiveChildren(domain: category.domain, id: category.id)
        let token = scopedApprovals.prepare(
            scope: "category",
            identity: categoryDeletionIdentity(domain: category.domain, id: category.id)
        )
        return DayTimelineCommandResponse(
            id: request.id,
            success: true,
            message: "Confirm archive of \(category.displayName)",
            categories: [category],
            confirmationToken: token
        )
    }

    private func confirmDeleteCategory(_ request: DayTimelineCommandRequest) throws {
        let category = try category(domain: request.categoryDomain!, id: request.itemID!)
        try ensureCategoryHasNoActiveChildren(domain: category.domain, id: category.id)
        guard let token = request.confirmationToken,
              scopedApprovals.consume(
                token: token,
                scope: "category",
                identity: categoryDeletionIdentity(domain: category.domain, id: category.id)
              )
        else {
            throw DayTimelineCommandError.confirmationRequired
        }
        switch category.domain {
        case .life:
            guard let value = fetch(PersistedLifeCategory.self).first(where: {
                $0.id.uuidString == category.id
            }) else { throw DayTimelineCommandError.notFound }
            value.isArchived = true
            value.updatedAt = .now
        case .deadline:
            guard let value = fetch(PersistedDeadlineCategory.self).first(where: {
                $0.id.uuidString == category.id
            }) else { throw DayTimelineCommandError.notFound }
            value.isArchived = true
            value.updatedAt = .now
        }
        try context.save()
    }

    private func listPlanOccurrences(_ request: DayTimelineCommandRequest) throws -> [DayTimelineCommandItem] {
        let interval = DateInterval(
            start: DayTimelineCommandValidator.date(request.rangeStart)!,
            end: DayTimelineCommandValidator.date(request.rangeEnd)!
        )
        let plans = fetch(PersistedScheduledEvent.self).filter { value in
            request.seriesID == nil || value.id.uuidString == request.seriesID
        }
        if request.seriesID != nil, plans.isEmpty {
            throw DayTimelineCommandError.notFound
        }
        return plans
            .flatMap { value in
                ScheduledEventRecurrence.occurrences(for: scheduledEvent(value), in: interval)
                    .map(occurrenceItem)
            }
            .sorted {
                if $0.occurrenceStart == $1.occurrenceStart { return $0.title < $1.title }
                return ($0.occurrenceStart ?? "") < ($1.occurrenceStart ?? "")
            }
    }

    private func prepareDeletePlanOccurrence(_ request: DayTimelineCommandRequest) throws -> DayTimelineCommandResponse {
        let occurrence = try planOccurrence(
            seriesID: request.seriesID!,
            start: DayTimelineCommandValidator.date(request.occurrenceStart)!
        )
        let token = scopedApprovals.prepare(
            scope: "planOccurrence",
            identity: occurrenceDeletionIdentity(
                seriesID: request.seriesID!,
                start: DayTimelineCommandValidator.date(request.occurrenceStart)!
            )
        )
        return DayTimelineCommandResponse(
            id: request.id,
            success: true,
            message: "Confirm exclusion of \(occurrence.title)",
            items: [occurrence],
            confirmationToken: token
        )
    }

    private func confirmDeletePlanOccurrence(_ request: DayTimelineCommandRequest) throws -> DayTimelineCommandItem {
        let occurrenceStart = DayTimelineCommandValidator.date(request.occurrenceStart)!
        let occurrence = try planOccurrence(seriesID: request.seriesID!, start: occurrenceStart)
        guard let token = request.confirmationToken,
              scopedApprovals.consume(
                token: token,
                scope: "planOccurrence",
                identity: occurrenceDeletionIdentity(seriesID: request.seriesID!, start: occurrenceStart)
              )
        else {
            throw DayTimelineCommandError.confirmationRequired
        }
        guard let series = fetch(PersistedScheduledEvent.self).first(where: {
            $0.id.uuidString == request.seriesID
        }) else { throw DayTimelineCommandError.notFound }
        let value = occurrenceStart.timeIntervalSinceReferenceDate
        if !series.excludedOccurrenceStartTimeValues.contains(value) {
            series.excludedOccurrenceStartTimeValues.append(value)
        }
        try context.save()
        var result = occurrence
        result.state = "excluded"
        return result
    }

    private func endPlanSeriesFrom(
        _ request: DayTimelineCommandRequest
    ) throws -> DayTimelineCommandItem {
        guard let series = fetch(PersistedScheduledEvent.self).first(where: {
            $0.id.uuidString == request.seriesID
        }) else { throw DayTimelineCommandError.notFound }
        guard let repeatRule = EventRepeatRule(rawValue: series.repeatRuleRawValue ?? ""),
              repeatRule.isRepeating else {
            throw DayTimelineCommandError.nonRepeatingOccurrence
        }
        let cutoffDate = DayTimelineCommandValidator.date(request.cutoffDate)!
        guard cutoffDate > series.startTime else {
            throw DayTimelineCommandError.invalidTimeRange
        }
        if let existingEndDate = series.repeatEndDate {
            if cutoffDate < existingEndDate {
                series.repeatEndDate = cutoffDate
                try context.save()
            }
        } else {
            series.repeatEndDate = cutoffDate
            try context.save()
        }
        return scheduledItem(series)
    }

    private func planOccurrence(seriesID: String, start: Date) throws -> DayTimelineCommandItem {
        guard let series = fetch(PersistedScheduledEvent.self).first(where: {
            $0.id.uuidString == seriesID
        }) else { throw DayTimelineCommandError.notFound }
        guard EventRepeatRule(rawValue: series.repeatRuleRawValue ?? "") != EventRepeatRule.none else {
            throw DayTimelineCommandError.nonRepeatingOccurrence
        }
        let interval = DateInterval(
            start: start.addingTimeInterval(-0.5),
            end: start.addingTimeInterval(0.5)
        )
        guard let occurrence = ScheduledEventRecurrence
            .occurrences(for: scheduledEvent(series), in: interval)
            .first(where: {
                abs($0.occurrenceStartTime.timeIntervalSince(start)) < 0.001
            })
        else {
            throw DayTimelineCommandError.occurrenceNotFound
        }
        return occurrenceItem(occurrence)
    }

    private func occurrenceDeletionIdentity(seriesID: String, start: Date) -> String {
        "\(seriesID)|\(start.timeIntervalSinceReferenceDate)"
    }

    private func categoryDeletionIdentity(domain: DayTimelineCategoryDomain, id: String) -> String {
        "\(domain.rawValue)|\(id)"
    }

    private func startFocus(_ request: DayTimelineCommandRequest) throws -> DayTimelineCommandItem {
        guard let title = request.title, !title.isEmpty else { throw DayTimelineCommandError.missingTitle }
        let now = Date.now
        let snapshot = SharedFocusSessionSnapshot(id: UUID(), title: title, mode: request.countdownSeconds == nil ? .openEnded : .countdown, countdownDurationSeconds: request.countdownSeconds, startedAt: now, pausedAt: nil, completedAt: nil, accumulatedPausedSeconds: 0, state: .running, originDeviceID: SharedFocusCoordinator.deviceID, revision: 1, updatedAt: now)
        for value in fetch(PersistedSharedFocusSession.self) where value.stateRawValue != SharedFocusSessionState.completed.rawValue { value.apply(SharedFocusSessionPolicy.transition(value.snapshot, action: .finish, at: now)) }
        let value = PersistedSharedFocusSession(snapshot: snapshot); context.insert(value); try context.save()
        return item(value.idValue, .focus, title, now, nil, nil, value.stateRawValue)
    }

    private func changeFocus(_ action: SharedFocusSessionAction) throws -> DayTimelineCommandItem {
        guard let value = fetch(PersistedSharedFocusSession.self).filter({$0.stateRawValue != SharedFocusSessionState.completed.rawValue}).max(by: {$0.updatedAt < $1.updatedAt}) else { throw DayTimelineCommandError.notFound }
        SharedFocusCoordinator.transition(value, action: action, in: context)
        return item(value.idValue, .focus, value.title, value.startedAt, value.completedAt, nil, value.stateRawValue)
    }

    private func find(kind: DayTimelineItemKind, id: String) throws -> DayTimelineCommandItem {
        guard let value = list(kind: kind).first(where: { $0.id == id }) else { throw DayTimelineCommandError.notFound }; return value
    }
    private func date(_ value: String?) -> Date { DayTimelineCommandValidator.date(value) ?? .now }
    private func requestedDate(_ value: String?) throws -> Date? {
        guard let value else { return nil }
        guard let parsed = DayTimelineCommandValidator.date(value) else { throw DayTimelineCommandError.invalidDate }
        return parsed
    }
    private func parsed(_ value: String?) -> Date? {
        DayTimelineCommandValidator.date(value)
    }
    private func normalizedMemoDate(_ date: Date?, calendar: Calendar = .current) -> Date? {
        date.map(calendar.startOfDay)
    }
    private func normalizedMemoTime(_ time: Date?, on date: Date?, calendar: Calendar = .current) -> Date? {
        guard let time, let date else { return nil }
        let components = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(
            bySettingHour: components.hour ?? 0,
            minute: components.minute ?? 0,
            second: 0,
            of: date
        )
    }
    private func cancelMemoReminderIfNeeded(_ identifier: String?) {
        guard let identifier else { return }
        LocalNotificationService.cancelNotification(identifier: identifier)
    }
    private func scheduleMemoReminderIfNeeded(_ value: PersistedTinyTaskItem) {
        guard value.completedAt == nil,
              let remindAt = value.remindAt,
              let identifier = value.reminderNotificationIdentifier
        else { return }
        let taskID = value.id
        let title = value.title
        Task { [weak self] in
            let scheduled = await LocalNotificationService.scheduleMemoReminder(
                title: title,
                at: remindAt,
                identifier: identifier
            )
            guard !scheduled,
                  let self,
                  let stored = self.fetch(PersistedTinyTaskItem.self).first(where: { $0.id == taskID }),
                  stored.reminderNotificationIdentifier == identifier
            else { return }
            stored.reminderNotificationIdentifier = nil
            try? self.context.save()
        }
    }
    private func fetch<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }

    private func lifeCategory(_ name: String?) throws -> PersistedLifeCategory {
        let all = fetch(PersistedLifeCategory.self)
        let values = all.filter { !$0.isArchived && !$0.isGroup }
        guard let name else {
            guard let first = values.sorted(by: lifeCategorySort).first else {
                throw DayTimelineCommandError.missingCategory
            }
            return first
        }
        return try matchedLifeCategory(name: name, values: values, all: all)
    }

    private func deadlineAssignment(_ name: String?) throws -> (id: UUID, displayName: String) {
        let allLife = fetch(PersistedLifeCategory.self)
        let taskCategories = allLife.filter {
            !$0.isArchived && !$0.isGroup && $0.isTaskCategory
        }
        let allDeadline = fetch(PersistedDeadlineCategory.self)
        let legacyCategories = allDeadline.filter { !$0.isArchived && !$0.isGroup }

        guard let name else {
            if let first = taskCategories.sorted(by: lifeCategorySort).first {
                return (first.id, lifeDisplayName(first, in: allLife))
            }
            if let first = legacyCategories.sorted(by: deadlineCategorySort).first {
                return (first.id, deadlineDisplayName(first, in: allDeadline))
            }
            throw DayTimelineCommandError.missingCategory
        }

        let normalized = normalizedCategoryName(name)
        let fullLife = taskCategories.filter {
            normalizedCategoryName(lifeDisplayName($0, in: allLife)) == normalized
        }
        let fullDeadline = legacyCategories.filter {
            normalizedCategoryName(deadlineDisplayName($0, in: allDeadline)) == normalized
        }
        let fullMatches = fullLife.map { ($0.id, lifeDisplayName($0, in: allLife)) }
            + fullDeadline.map { ($0.id, deadlineDisplayName($0, in: allDeadline)) }
        if fullMatches.count == 1 { return fullMatches[0] }
        if fullMatches.count > 1 { throw DayTimelineCommandError.ambiguousCategory }

        let leafLife = taskCategories.filter { normalizedCategoryName($0.name) == normalized }
        let leafDeadline = legacyCategories.filter { normalizedCategoryName($0.name) == normalized }
        let leafMatches = leafLife.map { ($0.id, lifeDisplayName($0, in: allLife)) }
            + leafDeadline.map { ($0.id, deadlineDisplayName($0, in: allDeadline)) }
        guard leafMatches.count == 1 else {
            if leafMatches.count > 1 { throw DayTimelineCommandError.ambiguousCategory }
            throw DayTimelineCommandError.missingCategory
        }
        return leafMatches[0]
    }

    private func matchedLifeCategory(
        name: String,
        values: [PersistedLifeCategory],
        all: [PersistedLifeCategory]
    ) throws -> PersistedLifeCategory {
        let normalized = normalizedCategoryName(name)
        let fullMatches = values.filter {
            normalizedCategoryName(lifeDisplayName($0, in: all)) == normalized
        }
        if fullMatches.count == 1 { return fullMatches[0] }
        if fullMatches.count > 1 { throw DayTimelineCommandError.ambiguousCategory }
        let leafMatches = values.filter { normalizedCategoryName($0.name) == normalized }
        guard leafMatches.count == 1 else {
            if leafMatches.count > 1 { throw DayTimelineCommandError.ambiguousCategory }
            throw DayTimelineCommandError.missingCategory
        }
        return leafMatches[0]
    }

    private func normalizedCategoryName(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func lifeDisplayName(
        _ category: PersistedLifeCategory,
        in categories: [PersistedLifeCategory]
    ) -> String {
        guard let parentID = category.parentId,
              let parent = categories.first(where: { $0.id == parentID })
        else { return category.name }
        return "\(parent.name) / \(category.name)"
    }

    private func deadlineDisplayName(
        _ category: PersistedDeadlineCategory,
        in categories: [PersistedDeadlineCategory]
    ) -> String {
        guard let parentID = category.parentId,
              let parent = categories.first(where: { $0.id == parentID })
        else { return category.name }
        return "\(parent.name) / \(category.name)"
    }

    private func lifeCategoryItem(
        _ value: PersistedLifeCategory,
        in categories: [PersistedLifeCategory]
    ) -> DayTimelineCommandCategory {
        DayTimelineCommandCategory(
            id: value.id.uuidString,
            domain: .life,
            name: value.name,
            displayName: lifeDisplayName(value, in: categories),
            symbolName: value.symbolName,
            colorName: value.colorName,
            parentCategoryID: value.parentId?.uuidString,
            sortOrder: value.sortOrder,
            isGroup: value.isGroup,
            isTaskCategory: value.isTaskCategory,
            isArchived: value.isArchived
        )
    }

    private func deadlineCategoryItem(
        _ value: PersistedDeadlineCategory,
        in categories: [PersistedDeadlineCategory]
    ) -> DayTimelineCommandCategory {
        DayTimelineCommandCategory(
            id: value.id.uuidString,
            domain: .deadline,
            name: value.name,
            displayName: deadlineDisplayName(value, in: categories),
            symbolName: value.symbolName,
            colorName: value.colorName,
            parentCategoryID: value.parentId?.uuidString,
            sortOrder: value.sortOrder,
            isGroup: value.isGroup,
            isTaskCategory: false,
            isArchived: value.isArchived
        )
    }

    private func category(
        domain: DayTimelineCategoryDomain,
        id: String
    ) throws -> DayTimelineCommandCategory {
        guard let uuid = UUID(uuidString: id) else { throw DayTimelineCommandError.notFound }
        switch domain {
        case .life:
            let categories = fetch(PersistedLifeCategory.self)
            guard let value = categories.first(where: { $0.id == uuid }) else {
                throw DayTimelineCommandError.notFound
            }
            return lifeCategoryItem(value, in: categories)
        case .deadline:
            let categories = fetch(PersistedDeadlineCategory.self)
            guard let value = categories.first(where: { $0.id == uuid }) else {
                throw DayTimelineCommandError.notFound
            }
            return deadlineCategoryItem(value, in: categories)
        }
    }

    private func ensureCategoryHasNoActiveChildren(
        domain: DayTimelineCategoryDomain,
        id: String
    ) throws {
        guard let uuid = UUID(uuidString: id) else { throw DayTimelineCommandError.notFound }
        let hasChildren: Bool
        switch domain {
        case .life:
            hasChildren = fetch(PersistedLifeCategory.self).contains {
                !$0.isArchived && $0.parentId == uuid
            }
        case .deadline:
            hasChildren = fetch(PersistedDeadlineCategory.self).contains {
                !$0.isArchived && $0.parentId == uuid
            }
        }
        if hasChildren { throw DayTimelineCommandError.categoryHasChildren }
    }

    private func resolvedUUID(_ value: String?) throws -> UUID? {
        guard let value else { return nil }
        guard let uuid = UUID(uuidString: value) else {
            throw DayTimelineCommandError.invalidCategoryParent
        }
        return uuid
    }

    private func updatedParentID(
        current: UUID?,
        requested: String?,
        clear: Bool?
    ) throws -> UUID? {
        if clear == true { return nil }
        if requested != nil { return try resolvedUUID(requested) }
        return current
    }

    private func validatedLifeParent(
        _ parentID: UUID?,
        categories: [PersistedLifeCategory],
        excluding id: UUID?
    ) throws -> PersistedLifeCategory? {
        guard let parentID else { return nil }
        guard parentID != id,
              let parent = categories.first(where: { $0.id == parentID && !$0.isArchived })
        else { throw DayTimelineCommandError.invalidCategoryParent }
        var ancestor = parent.parentId
        while let ancestorID = ancestor {
            if ancestorID == id { throw DayTimelineCommandError.invalidCategoryParent }
            ancestor = categories.first(where: { $0.id == ancestorID })?.parentId
        }
        return parent
    }

    private func validatedDeadlineParent(
        _ parentID: UUID?,
        categories: [PersistedDeadlineCategory],
        excluding id: UUID?
    ) throws -> PersistedDeadlineCategory? {
        guard let parentID else { return nil }
        guard parentID != id,
              let parent = categories.first(where: { $0.id == parentID && !$0.isArchived })
        else { throw DayTimelineCommandError.invalidCategoryParent }
        var ancestor = parent.parentId
        while let ancestorID = ancestor {
            if ancestorID == id { throw DayTimelineCommandError.invalidCategoryParent }
            ancestor = categories.first(where: { $0.id == ancestorID })?.parentId
        }
        return parent
    }

    private func rejectDuplicateLifeCategory(
        name: String,
        parentID: UUID?,
        categories: [PersistedLifeCategory],
        excluding id: UUID?
    ) throws {
        if categories.contains(where: {
            $0.id != id && !$0.isArchived && $0.parentId == parentID
                && normalizedCategoryName($0.name) == normalizedCategoryName(name)
        }) {
            throw DayTimelineCommandError.duplicateCategory
        }
    }

    private func rejectDuplicateDeadlineCategory(
        name: String,
        parentID: UUID?,
        categories: [PersistedDeadlineCategory],
        excluding id: UUID?
    ) throws {
        if categories.contains(where: {
            $0.id != id && !$0.isArchived && $0.parentId == parentID
                && normalizedCategoryName($0.name) == normalizedCategoryName(name)
        }) {
            throw DayTimelineCommandError.duplicateCategory
        }
    }

    private func nextSortOrder(
        _ categories: [PersistedLifeCategory],
        parentID: UUID?
    ) -> Int {
        (categories.filter { !$0.isArchived && $0.parentId == parentID }.map(\.sortOrder).max() ?? -1) + 1
    }

    private func nextSortOrder(
        _ categories: [PersistedDeadlineCategory],
        parentID: UUID?
    ) -> Int {
        (categories.filter { !$0.isArchived && $0.parentId == parentID }.map(\.sortOrder).max() ?? -1) + 1
    }

    private func lifeCategorySort(_ lhs: PersistedLifeCategory, _ rhs: PersistedLifeCategory) -> Bool {
        lhs.sortOrder == rhs.sortOrder ? lhs.name < rhs.name : lhs.sortOrder < rhs.sortOrder
    }

    private func deadlineCategorySort(
        _ lhs: PersistedDeadlineCategory,
        _ rhs: PersistedDeadlineCategory
    ) -> Bool {
        lhs.sortOrder == rhs.sortOrder ? lhs.name < rhs.name : lhs.sortOrder < rhs.sortOrder
    }

    private func scheduledEvent(_ value: PersistedScheduledEvent) -> ScheduledEvent {
        let categories = fetch(PersistedLifeCategory.self)
        let category = categories.first(where: { $0.id == value.categoryId })
        let presentationCategory = LifeCategory(
            id: category?.id ?? value.categoryId,
            name: category.map { lifeDisplayName($0, in: categories) } ?? "Other",
            symbolName: category?.symbolName ?? "circle",
            colorName: category?.colorName ?? "gray",
            sortOrder: category?.sortOrder ?? 0
        )
        return ScheduledEvent(
            id: value.id,
            title: value.title,
            category: presentationCategory,
            startTime: value.startTime,
            endTime: value.endTime,
            isAllDay: value.isAllDay,
            note: value.note,
            locationName: value.locationName,
            repeatRule: EventRepeatRule(rawValue: value.repeatRuleRawValue ?? "") ?? .none,
            repeatEndDate: value.repeatEndDate,
            excludedOccurrenceStartTimes: value.excludedOccurrenceStartTimeValues.map {
                Date(timeIntervalSinceReferenceDate: $0)
            },
            customRepeatInterval: value.customRepeatInterval,
            customRepeatUnitRawValue: value.customRepeatUnitRawValue ?? CustomRepeatUnit.week.rawValue,
            customRepeatWeekdayValues: value.customRepeatWeekdayValues,
            customRepeatMonthDayValues: value.customRepeatMonthDayValues,
            archivedAt: value.archivedAt,
            archivedOccurrenceStartTimes: value.archivedOccurrenceStartTimeValues.map { Date(timeIntervalSinceReferenceDate: $0) }
        )
    }

    private func occurrenceItem(_ occurrence: ScheduledEventOccurrence) -> DayTimelineCommandItem {
        return DayTimelineCommandItem(
            id: occurrence.id,
            kind: .plan,
            title: occurrence.event.title,
            start: formatted(occurrence.occurrenceStartTime),
            end: formatted(occurrence.occurrenceEndTime),
            due: nil,
            state: occurrence.isArchived ? "archived" : "occurrence",
            isAllDay: occurrence.event.isAllDay,
            categoryID: occurrence.event.category.id.uuidString,
            categoryName: occurrence.event.category.name,
            seriesID: occurrence.event.id.uuidString,
            occurrenceStart: formatted(occurrence.occurrenceStartTime),
            occurrenceEnd: formatted(occurrence.occurrenceEndTime),
            repeatEndDate: formatted(occurrence.event.repeatEndDate)
        )
    }
    private func scheduledItem(_ value: PersistedScheduledEvent) -> DayTimelineCommandItem {
        let categories = fetch(PersistedLifeCategory.self)
        let category = categories.first(where: { $0.id == value.categoryId })
        return DayTimelineCommandItem(
            id: value.id.uuidString,
            kind: .plan,
            title: value.title,
            start: formatted(value.startTime),
            end: formatted(value.endTime),
            due: nil,
            state: value.archivedAt == nil ? nil : "archived",
            isAllDay: value.isAllDay,
            categoryID: value.categoryId.uuidString,
            categoryName: category.map { lifeDisplayName($0, in: categories) },
            seriesID: value.id.uuidString,
            repeatEndDate: formatted(value.repeatEndDate)
        )
    }
    private func actualItem(_ value: PersistedActualSession) -> DayTimelineCommandItem {
        let categories = fetch(PersistedLifeCategory.self)
        let category = categories.first(where: { $0.id == value.categoryId })
        return DayTimelineCommandItem(
            id: value.id.uuidString,
            kind: .actual,
            title: value.title,
            start: formatted(value.startTime),
            end: formatted(value.endTime),
            due: nil,
            state: nil,
            categoryID: value.categoryId.uuidString,
            categoryName: category.map { lifeDisplayName($0, in: categories) }
        )
    }
    private func deadlineItem(_ value: PersistedDeadlineItem) -> DayTimelineCommandItem {
        let lifeCategories = fetch(PersistedLifeCategory.self)
        let legacyCategories = fetch(PersistedDeadlineCategory.self)
        let categoryName = lifeCategories.first(where: { $0.id == value.categoryId })
            .map { lifeDisplayName($0, in: lifeCategories) }
            ?? legacyCategories.first(where: { $0.id == value.categoryId })
                .map { deadlineDisplayName($0, in: legacyCategories) }
        return DayTimelineCommandItem(
            id: value.id.uuidString,
            kind: .ddl,
            title: value.title,
            start: nil,
            end: nil,
            due: formatted(value.dueDate),
            state: value.isCompleted ? "completed" : "open",
            categoryID: value.categoryId.uuidString,
            categoryName: categoryName
        )
    }
    private func memoItem(_ value: PersistedTinyTaskItem) -> DayTimelineCommandItem {
        DayTimelineCommandItem(
            id: value.id.uuidString,
            kind: .tinyTask,
            title: value.title,
            start: nil,
            end: nil,
            due: formatted(value.targetDate),
            state: value.completedAt == nil ? "open" : "completed",
            targetDate: formatted(value.targetDate),
            targetTime: formatted(value.targetTime),
            rangeStartDate: formatted(value.rangeStartDate),
            rangeStartTime: formatted(value.rangeStartTime),
            remindAt: formatted(value.remindAt),
            isHighImportance: value.isHighImportance,
            isCompleted: value.completedAt != nil
        )
    }
    private func formatted(_ value: Date?) -> String? {
        value.map(DayTimelineCommandValidator.formatter.string)
    }
    private func item(_ id: UUID, _ kind: DayTimelineItemKind, _ title: String, _ start: Date?, _ end: Date?, _ due: Date?, _ state: String?) -> DayTimelineCommandItem { item(id.uuidString, kind, title, start, end, due, state) }
    private func item(_ id: String, _ kind: DayTimelineItemKind, _ title: String, _ start: Date?, _ end: Date?, _ due: Date?, _ state: String?) -> DayTimelineCommandItem { DayTimelineCommandItem(id: id, kind: kind, title: title, start: start.map(DayTimelineCommandValidator.formatter.string), end: end.map(DayTimelineCommandValidator.formatter.string), due: due.map(DayTimelineCommandValidator.formatter.string), state: state) }
}
