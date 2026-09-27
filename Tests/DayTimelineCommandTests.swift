import Foundation

@main
enum DayTimelineCommandTests {
    static func main() throws {
        let valid = DayTimelineCommandRequest(
            id: UUID(), command: .create, kind: .plan, itemID: nil,
            title: "Lecture", start: "2026-09-08T09:00:00Z",
            end: "2026-09-08T10:00:00Z", due: nil,
            categoryName: "Study", note: nil, taskKind: nil,
            countdownSeconds: nil, confirmationToken: nil
        )
        try DayTimelineCommandValidator.validate(valid)
        var invalid = valid
        invalid.end = "2026-09-08T08:00:00Z"
        do {
            try DayTimelineCommandValidator.validate(invalid)
            assertionFailure("Expected invalid range")
        } catch DayTimelineCommandError.invalidTimeRange {}

        var missingDDLDate = valid
        missingDDLDate.kind = .ddl
        missingDDLDate.start = nil
        missingDDLDate.end = nil
        do {
            try DayTimelineCommandValidator.validate(missingDDLDate)
            assertionFailure("Expected DDL date")
        } catch DayTimelineCommandError.invalidDate {}

        var invalidUpdate = valid
        invalidUpdate.command = .update
        invalidUpdate.itemID = "abc"
        invalidUpdate.start = "not-a-date"
        invalidUpdate.end = nil
        do {
            try DayTimelineCommandValidator.validate(invalidUpdate)
            assertionFailure("Expected invalid update date")
        } catch DayTimelineCommandError.invalidDate {}

        assert(DayTimelineCategoryUpdatePolicy.domain(for: .plan) == .life)
        assert(DayTimelineCategoryUpdatePolicy.domain(for: .actual) == .life)
        assert(DayTimelineCategoryUpdatePolicy.domain(for: .ddl) == .deadline)
        assert(DayTimelineCategoryUpdatePolicy.domain(for: .personalTask) == nil)
        assert(DayTimelineCategoryUpdatePolicy.domain(for: .tinyTask) == nil)

        let categoryRequestData = Data(
            #"{"id":"00000000-0000-0000-0000-000000000003","command":"createCategory","categoryDomain":"life","name":"ST3131","parentCategoryID":"00000000-0000-0000-0000-000000000004","symbolName":"book","colorName":"blue","sortOrder":2,"isTaskCategory":true}"#.utf8
        )
        let categoryRequest = try JSONDecoder().decode(
            DayTimelineCommandRequest.self,
            from: categoryRequestData
        )
        assert(categoryRequest.command == .createCategory)
        assert(categoryRequest.categoryDomain == .life)
        assert(categoryRequest.name == "ST3131")
        assert(categoryRequest.parentCategoryID == "00000000-0000-0000-0000-000000000004")
        assert(categoryRequest.isTaskCategory == true)

        let occurrenceRequestData = Data(
            #"{"id":"00000000-0000-0000-0000-000000000005","command":"listPlanOccurrences","rangeStart":"2026-09-01T00:00:00Z","rangeEnd":"2026-09-08T00:00:00Z","seriesID":"00000000-0000-0000-0000-000000000006"}"#.utf8
        )
        let occurrenceRequest = try JSONDecoder().decode(
            DayTimelineCommandRequest.self,
            from: occurrenceRequestData
        )
        try DayTimelineCommandValidator.validate(occurrenceRequest)
        assert(occurrenceRequest.command == .listPlanOccurrences)
        assert(occurrenceRequest.seriesID == "00000000-0000-0000-0000-000000000006")

        let endSeriesRequestData = Data(
            #"{"id":"00000000-0000-0000-0000-000000000007","command":"endPlanSeriesFrom","seriesID":"00000000-0000-0000-0000-000000000006","cutoffDate":"2026-11-14T00:00:00Z"}"#.utf8
        )
        let endSeriesRequest = try JSONDecoder().decode(
            DayTimelineCommandRequest.self,
            from: endSeriesRequestData
        )
        try DayTimelineCommandValidator.validate(endSeriesRequest)
        assert(endSeriesRequest.command == .endPlanSeriesFrom)
        assert(endSeriesRequest.seriesID == "00000000-0000-0000-0000-000000000006")
        assert(endSeriesRequest.cutoffDate == "2026-11-14T00:00:00Z")

        var missingSeriesCutoff = endSeriesRequest
        missingSeriesCutoff.cutoffDate = nil
        do {
            try DayTimelineCommandValidator.validate(missingSeriesCutoff)
            assertionFailure("Expected cutoff date")
        } catch DayTimelineCommandError.invalidDate {}

        let extendedRequestData = Data(
            #"{"id":"00000000-0000-0000-0000-000000000001","command":"create","kind":"plan","title":"Conference","start":"2026-09-10T00:00:00Z","end":"2026-09-12T00:00:00Z","isAllDay":true,"targetDate":"2026-09-12T00:00:00Z","targetTime":"2026-09-12T09:30:00Z","rangeStartDate":"2026-09-10T00:00:00Z","rangeStartTime":"2026-09-10T08:30:00Z","remindAt":"2026-09-10T08:00:00Z","isHighImportance":true,"isCompleted":false}"#.utf8
        )
        let extendedRequest = try JSONDecoder().decode(
            DayTimelineCommandRequest.self,
            from: extendedRequestData
        )
        assert(extendedRequest.isAllDay == true)
        assert(extendedRequest.targetDate == "2026-09-12T00:00:00Z")
        assert(extendedRequest.targetTime == "2026-09-12T09:30:00Z")
        assert(extendedRequest.rangeStartDate == "2026-09-10T00:00:00Z")
        assert(extendedRequest.rangeStartTime == "2026-09-10T08:30:00Z")
        assert(extendedRequest.remindAt == "2026-09-10T08:00:00Z")
        assert(extendedRequest.isHighImportance == true)
        assert(extendedRequest.isCompleted == false)

        let normalizedAllDay = DayTimelineAllDayPolicy.normalizedRange(
            start: Date(timeIntervalSince1970: 1_789_002_000),
            end: Date(timeIntervalSince1970: 1_789_005_600),
            calendar: Calendar(identifier: .gregorian)
        )
        assert(normalizedAllDay.end > normalizedAllDay.start)
        assert(
            Calendar(identifier: .gregorian).dateComponents(
                [.hour, .minute, .second],
                from: normalizedAllDay.start
            ) == DateComponents(hour: 0, minute: 0, second: 0)
        )

        let memoID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let futureReminder = Date(timeIntervalSince1970: 500)
        assert(
            DayTimelineMemoCommandPolicy.reminderIdentifier(
                id: memoID,
                remindAt: futureReminder,
                now: Date(timeIntervalSince1970: 100)
            ) == "memo-00000000-0000-0000-0000-000000000002-reminder"
        )
        assert(
            DayTimelineMemoCommandPolicy.reminderIdentifier(
                id: memoID,
                remindAt: Date(timeIntervalSince1970: 50),
                now: Date(timeIntervalSince1970: 100)
            ) == nil
        )

        let approvals = DayTimelineDeletionApprovals()
        let token = approvals.prepare(kind: .actual, itemID: "abc", now: Date(timeIntervalSince1970: 100))
        assert(approvals.consume(token: token, kind: .actual, itemID: "abc", now: Date(timeIntervalSince1970: 399)))
        assert(!approvals.consume(token: token, kind: .actual, itemID: "abc", now: Date(timeIntervalSince1970: 400)))
    }
}
