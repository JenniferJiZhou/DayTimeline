import Foundation
import Observation
import SwiftData

enum AppCaptureConfirmationError: LocalizedError {
    case emptyTitle
    case invalidTimeRange
    case missingPendingSession
    case sessionNotConfirmable

    var errorDescription: String? {
        switch self {
        case .emptyTitle:
            "Enter a title before confirming."
        case .invalidTimeRange:
            "The end time must be later than the start time."
        case .missingPendingSession:
            "This pending session no longer exists."
        case .sessionNotConfirmable:
            "Only Ready or Review sessions can be confirmed."
        }
    }
}

private enum ActualSessionOrigin {
    static let appCapture = "appCapture"
    static let legacyAppCaptureNote = "Confirmed from App Capture"
    static let appCaptureMergeGap: TimeInterval = 3 * 60
}

private struct DeadlineReminderSchedule {
    var remindAt: Date
    var occurrenceDueDate: Date
    var identifier: String
}

private struct TinyTaskSignature: Equatable {
    var id: UUID
    var title: String
    var targetDate: Date?
    var rangeStartDate: Date?
    var targetTime: Date?
    var rangeStartTime: Date?
    var remindAt: Date?
    var reminderNotificationIdentifier: String?
    var isHighImportance: Bool
    var createdAt: Date
    var completedAt: Date?
    var sortOrder: Int
    var isArchived: Bool

    init(_ task: PersistedTinyTaskItem) {
        id = task.id
        title = task.title
        targetDate = task.targetDate
        rangeStartDate = task.rangeStartDate
        targetTime = task.targetTime
        rangeStartTime = task.rangeStartTime
        remindAt = task.remindAt
        reminderNotificationIdentifier = task.reminderNotificationIdentifier
        isHighImportance = task.isHighImportance
        createdAt = task.createdAt
        completedAt = task.completedAt
        sortOrder = task.sortOrder
        isArchived = task.isArchived
    }
}

struct CalendarTimeContext: Equatable {
    var dayStart: Date
    var timeZoneIdentifier: String

    static func current(now: Date = .now) -> Self {
        let calendar = Calendar.current
        return CalendarTimeContext(
            dayStart: calendar.startOfDay(for: now),
            timeZoneIdentifier: calendar.timeZone.identifier
        )
    }
}

// @Observable tracks each property separately, so a view re-renders only when
// a property it read changes.
@MainActor
@Observable
final class CalendarStore {
    private(set) var categories: [LifeCategory] = []
    private(set) var scheduledEvents: [ScheduledEvent] = [] {
        didSet { invalidateQueryCaches() }
    }
    private(set) var deadlineCategories: [DeadlineCategory] = []
    private(set) var deadlines: [DeadlineItem] = []
    private(set) var tinyTasks: [PersistedTinyTaskItem] = []
    private(set) var deadlineRevision: UInt64 = 0
    /// Bumped once per store change that views may need to react to as a whole
    /// (every reload, a timer completion, a time-zone change). Views that cache
    /// derived data, such as the week timeline's working set, observe this
    /// instead of every individual property.
    private(set) var contentRevision: UInt64 = 0
    /// Today's start and the current time zone. Updated on every reload, timer
    /// completion, time-zone change and calendar day change (RootView observes
    /// NSCalendarDayChanged), and equal values do not count as a change. Views
    /// whose output depends on "today" or on the time zone read it, so they roll
    /// over at midnight even when no data changed.
    private(set) var timeContext = CalendarTimeContext.current()
    /// Bumped whenever the logged sessions a view may have read changed. Session
    /// queries read the database by date window instead of holding every
    /// session in memory, so this is what makes their readers re-render.
    private(set) var sessionsRevision: UInt64 = 0

    private let modelContext: ModelContext

    // MARK: Logged sessions, loaded by window

    /// What a session read asks the database for. Range reads are split into
    /// calendar-month chunks (in UTC, so chunk edges do not move with the time
    /// zone) and each chunk is fetched once and reused.
    private enum SessionQueryKey: Hashable {
        case chunk(start: Date, end: Date)
        case loggedLinks(start: Date, end: Date)
        case plannedOverlap(start: Date, end: Date)
        case linkedTask(kind: String, id: String)
        case byID(UUID)
    }

    private static let sessionQueryLimit = 24
    private static let sessionChunkCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    // Written while views read queries in body, so not tracked (see the query
    // caches below); readers depend on sessionsRevision instead.
    @ObservationIgnored private var sessionQueryCache: [SessionQueryKey: [ActualSession]] = [:]
    @ObservationIgnored private var sessionQueryOrder: [SessionQueryKey] = []
    @ObservationIgnored private var sessionCategoryLookup: [UUID: LifeCategory] = [:]
    @ObservationIgnored private var sessionEvictionCount = 0
    @ObservationIgnored private var lastReloadedAt: Date = .distantPast
    @ObservationIgnored private var sessionFallbackCategory: LifeCategory?

    private func cachedSessions(for key: SessionQueryKey) -> [ActualSession] {
        if let sessions = sessionQueryCache[key] {
            if let index = sessionQueryOrder.firstIndex(of: key), index != sessionQueryOrder.count - 1 {
                sessionQueryOrder.remove(at: index)
                sessionQueryOrder.append(key)
            }
            return sessions
        }
        if sessionQueryOrder.count >= Self.sessionQueryLimit {
            let evicted = sessionQueryOrder.removeFirst()
            sessionQueryCache[evicted] = nil
            sessionEvictionCount &+= 1
            // Derived results may have been built from the evicted read, and an
            // evicted read is no longer revalidated, so drop them too.
            invalidateQueryCaches()
        }
        let sessions = fetchSessions(for: key)
        sessionQueryCache[key] = sessions
        sessionQueryOrder.append(key)
        return sessions
    }

    /// Re-reads every cached session query and, if any answer changed (or the
    /// categories they embed did), publishes a new sessionsRevision. Called after
    /// every reload and every session write, including changes saved by other
    /// contexts (the command inbox, a CloudKit import). Cost depends on how many
    /// windows are on screen, not on how many sessions exist.
    private func revalidateSessionQueries() {
        var refreshed: [SessionQueryKey: [ActualSession]] = [:]
        var changed = false
        for key in sessionQueryOrder {
            let sessions = fetchSessions(for: key)
            refreshed[key] = sessions
            if sessions != sessionQueryCache[key] {
                changed = true
            }
        }
        guard changed else { return }
        sessionQueryCache = refreshed
        invalidateQueryCaches()
        sessionsRevision &+= 1
    }

    private func fetchSessions(for key: SessionQueryKey) -> [ActualSession] {
        let byTime = [SortDescriptor(\PersistedActualSession.startTime), SortDescriptor(\PersistedActualSession.endTime)]
        var descriptor: FetchDescriptor<PersistedActualSession>
        switch key {
        case let .chunk(start, end):
            descriptor = FetchDescriptor(
                predicate: #Predicate { $0.startTime < end && $0.endTime > start },
                sortBy: byTime
            )
        case let .loggedLinks(start, end):
            descriptor = FetchDescriptor(predicate: #Predicate { session in
                session.linkedScheduledEventId != nil
                    && (session.plannedOccurrenceStartTime.flatMap { $0 >= start && $0 <= end } ?? false)
            })
        case let .plannedOverlap(start, end):
            descriptor = FetchDescriptor(
                predicate: #Predicate { session in
                    (session.plannedOccurrenceStartTime.flatMap { $0 < end } ?? false)
                        && (session.plannedOccurrenceEndTime.flatMap { $0 > start } ?? false)
                },
                sortBy: byTime
            )
        case let .linkedTask(kind, id):
            let optionalKind: String? = kind
            let optionalID: String? = id
            descriptor = FetchDescriptor(
                predicate: #Predicate { $0.linkedTaskKindRaw == optionalKind && $0.linkedTaskId == optionalID },
                sortBy: byTime
            )
        case let .byID(id):
            descriptor = FetchDescriptor(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
        }
        do {
            return try modelContext.fetch(descriptor).map(makeActualSession)
        } catch {
            assertionFailure("Unable to fetch actual sessions: \(error)")
            return []
        }
    }

    private func makeActualSession(from session: PersistedActualSession) -> ActualSession {
        ActualSession(
            id: session.id,
            title: session.title,
            category: sessionCategoryLookup[session.categoryId]
                ?? sessionFallbackCategory
                ?? Self.defaultCategories().last!,
            startTime: session.startTime,
            endTime: session.endTime,
            note: session.note,
            locationName: session.locationName,
            linkedScheduledEventId: session.linkedScheduledEventId,
            plannedOccurrenceStartTime: session.plannedOccurrenceStartTime,
            plannedOccurrenceEndTime: session.plannedOccurrenceEndTime,
            plannedTitleSnapshot: session.plannedTitleSnapshot,
            plannedCategoryNameSnapshot: session.plannedCategoryNameSnapshot,
            plannedLocationSnapshot: session.plannedLocationSnapshot,
            plannedNoteSnapshot: session.plannedNoteSnapshot,
            linkedTaskKindRaw: session.linkedTaskKindRaw,
            linkedTaskId: session.linkedTaskId,
            linkedTaskTitleSnapshot: session.linkedTaskTitleSnapshot,
            linkedTaskCategoryNameSnapshot: session.linkedTaskCategoryNameSnapshot,
            linkedTaskDateSnapshot: session.linkedTaskDateSnapshot,
            linkedDeadlineOccurrenceDueDate: session.linkedDeadlineOccurrenceDueDate,
            originRawValue: session.originRawValue,
            offTask: ActualOffTask.decode(session.offTaskJSON)?.normalized(duration: session.endTime.timeIntervalSince(session.startTime))
        )
    }

    private func sessionChunkKeys(covering interval: DateInterval) -> [SessionQueryKey] {
        let calendar = Self.sessionChunkCalendar
        guard var start = calendar.dateInterval(of: .month, for: interval.start)?.start else { return [] }
        var keys: [SessionQueryKey] = []
        repeat {
            guard let next = calendar.date(byAdding: .month, value: 1, to: start) else { break }
            keys.append(.chunk(start: start, end: next))
            start = next
        } while start < interval.end
        return keys
    }

    /// Sessions overlapping `interval`, sorted by start then end.
    private func sessionsOverlapping(_ interval: DateInterval) -> [ActualSession] {
        var seen = Set<UUID>()
        var result: [ActualSession] = []
        for key in sessionChunkKeys(covering: interval) {
            for session in cachedSessions(for: key)
            where session.startTime < interval.end
                && session.endTime > interval.start
                && seen.insert(session.id).inserted {
                result.append(session)
            }
        }
        return result.sorted {
            $0.startTime == $1.startTime ? $0.endTime < $1.endTime : $0.startTime < $1.startTime
        }
    }

    /// The logged-occurrence index for plan occurrences starting in `interval`,
    /// widened by the match policy's one-second tolerance.
    private func loggedOccurrenceIndex(for interval: DateInterval) -> LoggedOccurrenceIndex {
        let links = cachedSessions(for: .loggedLinks(
            start: interval.start.addingTimeInterval(-1),
            end: interval.end.addingTimeInterval(1)
        ))
        return LoggedOccurrenceIndex(links: links.map { ($0.linkedScheduledEventId, $0.plannedOccurrenceStartTime) })
    }

    // Views ask for the same days and weeks many times per render. Results only
    // depend on `scheduledEvents`, the session reads, the range, and the calendar
    // (recurrence expansion does not read the current time), so they are cached
    // per range and dropped whenever either array changes. If recurrence ever
    // starts depending on `Date.now`, these caches must be invalidated on time too.
    private struct QueryRangeKey: Hashable {
        var start: Date
        var end: Date
        var calendarIdentifier: Calendar.Identifier
        var timeZoneIdentifier: String
        var firstWeekday: Int

        init(_ interval: DateInterval, calendar: Calendar) {
            start = interval.start
            end = interval.end
            calendarIdentifier = calendar.identifier
            timeZoneIdentifier = calendar.timeZone.identifier
            firstWeekday = calendar.firstWeekday
        }
    }

    private static let queryCacheLimit = 120
    // The caches are written while views read queries in body, so they must not
    // be tracked: a tracked write would notify every reader on each cache hit.
    // Because a cache hit skips reading the source arrays, every cached query
    // first calls access(keyPath:) on the arrays it depends on, so the reading
    // view still re-renders when they change.
    @ObservationIgnored private var occurrenceCache: [QueryRangeKey: [ScheduledEventOccurrence]] = [:]
    @ObservationIgnored private var normalTimelineOccurrenceCache: [QueryRangeKey: [ScheduledEventOccurrence]] = [:]
    @ObservationIgnored private var actualSessionDayCache: [QueryRangeKey: [ActualSession]] = [:]
    @ObservationIgnored private var actualSessionRangeCache: [DateInterval: [ActualSession]] = [:]
    @ObservationIgnored private var tinyTaskSignatures: [TinyTaskSignature] = []

    private func invalidateQueryCaches() {
        occurrenceCache.removeAll()
        normalTimelineOccurrenceCache.removeAll()
        actualSessionDayCache.removeAll()
        actualSessionRangeCache.removeAll()
    }

    /// Not `inout`: computing a value can read sessions, and evicting a session
    /// read clears these caches, which would conflict with an inout borrow.
    private func cached<Key: Hashable, Value>(
        _ cache: ReferenceWritableKeyPath<CalendarStore, [Key: Value]>,
        _ key: Key,
        _ compute: () -> Value
    ) -> Value {
        if let value = self[keyPath: cache][key] { return value }
        let evictionsBefore = sessionEvictionCount
        let value = compute()
        // A value built from a session read that was evicted meanwhile would no
        // longer be revalidated, so it is returned but not kept.
        guard sessionEvictionCount == evictionsBefore else { return value }
        if self[keyPath: cache].count >= Self.queryCacheLimit { self[keyPath: cache].removeAll() }
        self[keyPath: cache][key] = value
        return value
    }

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        purgeExpiredAppCaptureReviews()
        reconcileDefaultCategoryDuplicatesIfNeeded()
        seedDefaultCategoriesIfNeeded()
        assignIPhoneCategoryToAppCaptureDataIfNeeded()
        seedDefaultDeadlineCategoriesIfNeeded()
        reload()
    }

    /// Skips the reload when the store reloaded moments ago. At launch the store
    /// loads in init, then the first screen appears and the scene becomes
    /// active; without this the same data is read three times in a row.
    func refreshFromPersistentStoreIfStale(olderThan seconds: TimeInterval = 2) {
        guard Date.now.timeIntervalSince(lastReloadedAt) >= seconds else { return }
        refreshFromPersistentStore()
    }

    func refreshFromPersistentStore() {
        reconcileDefaultCategoryDuplicatesIfNeeded()
        assignIPhoneCategoryToAppCaptureDataIfNeeded()
        reload()
    }

    func invalidateDeadlineProjection() {
        deadlineRevision &+= 1
        updateTimeContext()
        contentRevision &+= 1
    }

    private func updateTimeContext() {
        let current = CalendarTimeContext.current()
        if current != timeContext {
            timeContext = current
        }
    }

    func scheduledEvents(on date: Date, calendar: Calendar = .current) -> [ScheduledEvent] {
        events(
            scheduledEvents,
            intersecting: date,
            calendar: calendar,
            startTime: \.startTime,
            endTime: \.endTime
        )
        .sorted { $0.startTime < $1.startTime }
    }

    func scheduledEventOccurrences(on date: Date, calendar: Calendar = .current) -> [ScheduledEventOccurrence] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return []
        }

        return scheduledEventOccurrences(in: dayInterval, calendar: calendar)
    }

    func timedScheduledEventOccurrences(on date: Date, calendar: Calendar = .current) -> [ScheduledEventOccurrence] {
        scheduledEventOccurrences(on: date, calendar: calendar)
            .filter { !$0.event.isAllDay }
    }

    func scheduledEventOccurrencesForNormalTimeline(
        on date: Date,
        calendar: Calendar = .current
    ) -> [ScheduledEventOccurrence] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return []
        }

        return scheduledEventOccurrencesForNormalTimeline(in: dayInterval, calendar: calendar)
    }

    func allDayScheduledEventOccurrencesForNormalTimeline(
        on date: Date,
        calendar: Calendar = .current
    ) -> [ScheduledEventOccurrence] {
        scheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar)
            .filter { $0.event.isAllDay }
    }

    func timedScheduledEventOccurrencesForNormalTimeline(
        on date: Date,
        calendar: Calendar = .current
    ) -> [ScheduledEventOccurrence] {
        scheduledEventOccurrencesForNormalTimeline(on: date, calendar: calendar)
            .filter { !$0.event.isAllDay }
    }

    func scheduledEventOccurrences(
        in interval: DateInterval,
        calendar: Calendar = .current
    ) -> [ScheduledEventOccurrence] {
        access(keyPath: \.scheduledEvents)
        return cached(\.occurrenceCache, QueryRangeKey(interval, calendar: calendar)) {
            expandScheduledEventOccurrences(in: interval, calendar: calendar)
        }
    }

    private func expandScheduledEventOccurrences(
        in interval: DateInterval,
        calendar: Calendar
    ) -> [ScheduledEventOccurrence] {
        scheduledEvents
            .flatMap { event in
                ScheduledEventRecurrence.occurrences(
                    for: event,
                    in: interval,
                    calendar: calendar
                )
            }
            .sorted {
                if $0.occurrenceStartTime == $1.occurrenceStartTime {
                    return $0.occurrenceEndTime < $1.occurrenceEndTime
                }

                return $0.occurrenceStartTime < $1.occurrenceStartTime
            }
    }

    func scheduledEventOccurrencesForNormalTimeline(
        in interval: DateInterval,
        calendar: Calendar = .current
    ) -> [ScheduledEventOccurrence] {
        access(keyPath: \.scheduledEvents)
        access(keyPath: \.sessionsRevision)
        return cached(\.normalTimelineOccurrenceCache, QueryRangeKey(interval, calendar: calendar)) {
            let index = loggedOccurrenceIndex(for: interval)
            return scheduledEventOccurrences(in: interval, calendar: calendar)
                .filter { occurrence in
                    !occurrence.isArchived && !index.contains(
                        eventID: occurrence.event.id,
                        occurrenceStart: occurrence.occurrenceStartTime
                    )
                }
        }
    }

    func isScheduledOccurrenceLogged(
        eventId: UUID,
        occurrenceStartTime: Date
    ) -> Bool {
        access(keyPath: \.sessionsRevision)
        guard let day = Self.sessionChunkCalendar.dateInterval(of: .day, for: occurrenceStartTime) else {
            return false
        }
        return loggedOccurrenceIndex(for: day).contains(eventID: eventId, occurrenceStart: occurrenceStartTime)
    }

    func actualSessions(on date: Date, calendar: Calendar = .current) -> [ActualSession] {
        access(keyPath: \.sessionsRevision)
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return []
        }

        return cached(\.actualSessionDayCache, QueryRangeKey(dayInterval, calendar: calendar)) {
            sessionsOverlapping(dayInterval)
        }
    }

    func tinyTasks(for date: Date, calendar: Calendar = .current) -> [PersistedTinyTaskItem] {
        tinyTasks
            .filter { task in
                !task.isArchived
                    && TinyTaskPresentation.isVisible(task, on: date, calendar: calendar)
            }
            .sorted(by: Self.tinyTaskSort)
    }

    func deadlines(
        overlapping day: Date,
        calendar: Calendar = .current
    ) -> [DeadlineItem] {
        deadlineOccurrences(on: day, calendar: calendar)
            .map(\.displayDeadline)
            .sorted(by: Self.deadlineSort)
    }

    func deadlineOccurrences(on day: Date, calendar: Calendar = .current) -> [DeadlineOccurrence] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: day) else {
            return []
        }

        return deadlineOccurrences(in: dayInterval, calendar: calendar)
    }

    func deadlineOccurrences(
        in interval: DateInterval,
        calendar: Calendar = .current
    ) -> [DeadlineOccurrence] {
        deadlines
            .flatMap { deadline in
                DeadlineRecurrence.occurrences(
                    for: deadline,
                    in: interval,
                    calendar: calendar
                )
            }
            .sorted {
                if $0.occurrenceDueDate == $1.occurrenceDueDate {
                    return $0.deadline.createdAt < $1.deadline.createdAt
                }

                return $0.occurrenceDueDate < $1.occurrenceDueDate
            }
    }

    func actualSessions(in interval: DateInterval) -> [ActualSession] {
        access(keyPath: \.sessionsRevision)
        return cached(\.actualSessionRangeCache, interval) {
            sessionsOverlapping(interval)
        }
    }

    func totalActualDuration(in interval: DateInterval) -> TimeInterval {
        actualSessions(in: interval).reduce(0) { total, session in
            total + overlapDuration(
                itemStart: session.startTime,
                itemEnd: session.endTime,
                within: interval
            )
        }
    }

    func actualDurationByCategory(in interval: DateInterval) -> [(category: LifeCategory, duration: TimeInterval)] {
        var durationsByCategory: [LifeCategory: TimeInterval] = [:]

        for session in actualSessions(in: interval) {
            let duration = overlapDuration(
                itemStart: session.startTime,
                itemEnd: session.endTime,
                within: interval
            )

            guard duration > 0 else {
                continue
            }

            durationsByCategory[session.category, default: 0] += duration
        }

        return durationsByCategory
            .map { (category: $0.key, duration: $0.value) }
            .sorted {
                if $0.category.sortOrder == $1.category.sortOrder {
                    return $0.category.name < $1.category.name
                }

                return $0.category.sortOrder < $1.category.sortOrder
            }
    }

    func addScheduledEvent(_ event: ScheduledEvent) {
        insertScheduledEvent(event)
        saveAndReload()
    }

    @discardableResult
    private func insertScheduledEvent(_ event: ScheduledEvent) -> PersistedScheduledEvent {
        let stored = PersistedScheduledEvent(
                id: event.id,
                title: event.title,
                categoryId: event.category.id,
                startTime: event.startTime,
                endTime: event.endTime,
                isAllDay: event.isAllDay,
                note: event.note,
                locationName: event.locationName,
                repeatRuleRawValue: event.repeatRule.rawValue,
                repeatEndDate: event.repeatEndDate,
                excludedOccurrenceStartTimeValues: event.excludedOccurrenceStartTimes.map(\.timeIntervalSinceReferenceDate),
                customRepeatInterval: event.normalizedCustomRepeatInterval,
                customRepeatUnitRawValue: event.customRepeatUnit.rawValue,
                customRepeatWeekdayValues: event.customWeekdayValues(calendar: .current),
                customRepeatMonthDayValues: event.customMonthDayValues(calendar: .current),
                linkedTaskKindRaw: event.linkedTaskKindRaw,
                linkedTaskId: event.linkedTaskId,
                linkedTaskTitleSnapshot: event.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: event.linkedTaskCategoryNameSnapshot,
                linkedTaskDateSnapshot: event.linkedTaskDateSnapshot,
                linkedDeadlineOccurrenceDueDate: event.linkedDeadlineOccurrenceDueDate,
                archivedAt: event.archivedAt,
                archivedOccurrenceStartTimeValues: (event.archivedOccurrenceStartTimes ?? []).map(\.timeIntervalSinceReferenceDate)
            )
        modelContext.insert(stored)
        return stored
    }

    @discardableResult
    func addActualSession(_ session: ActualSession) -> Bool {
        addActualSessions([session])
    }

    @discardableResult
    func addActualSessions(_ sessions: [ActualSession]) -> Bool {
        guard !sessions.isEmpty else {
            return true
        }

        for session in sessions {
            insertActualSession(session)
        }
        return saveAndReload()
    }

    @discardableResult
    func saveTimerCompletion(
        sessions: [ActualSession],
        linkedItemSelection: LinkedTimeBlockItemSelection?,
        projectProgressText: String,
        completedAt: Date,
        timer: PersistedActiveTimer
    ) -> Bool {
        guard !sessions.isEmpty else {
            return false
        }

        let candidateOriginKeys = sessions.compactMap(\.originRawValue)
        let existingOriginKeys: Set<String> = candidateOriginKeys.isEmpty ? [] : Set(
            ((try? modelContext.fetch(FetchDescriptor<PersistedActualSession>(
                predicate: #Predicate { session in
                    session.originRawValue.flatMap { candidateOriginKeys.contains($0) } ?? false
                }
            ))) ?? []).compactMap(\.originRawValue)
        )
        let sessionsToInsert = sessions.filter { session in
            guard let originKey = session.originRawValue else {
                return true
            }
            return FocusTimerCompletionPolicy.shouldInsert(
                originKey: originKey,
                existingOriginKeys: existingOriginKeys
            )
        }

        for session in sessionsToInsert {
            insertActualSession(session)
        }
        if !sessionsToInsert.isEmpty {
            stageProjectProgressEntry(
                for: linkedItemSelection,
                text: projectProgressText,
                at: completedAt
            )
        }
        modelContext.delete(timer)

        guard save() else {
            modelContext.rollback()
            return false
        }

        revalidateSessionQueries()
        // This is the one store change that skips reload(), so it refreshes the
        // time context itself; a timer saved just after midnight must still
        // roll day-dependent views over.
        updateTimeContext()
        contentRevision &+= 1
        return true
    }

    func confirmAppCaptureSession(
        id: UUID,
        title: String,
        startTime: Date,
        endTime: Date,
        category: LifeCategory,
        confirmedAt: Date = .now
    ) throws {
        guard endTime > startTime else {
            throw AppCaptureConfirmationError.invalidTimeRange
        }
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTitle.isEmpty else {
            throw AppCaptureConfirmationError.emptyTitle
        }
        guard let pending = try fetchAppCaptureSessions().first(where: { $0.id == id }) else {
            throw AppCaptureConfirmationError.missingPendingSession
        }

        if pending.state == .confirmed {
            return
        }
        guard pending.state == .ready || pending.state == .needsReview else {
            throw AppCaptureConfirmationError.sessionNotConfirmable
        }

        try stageAppCaptureConfirmation(
            pending,
            title: normalizedTitle,
            startTime: startTime,
            endTime: endTime,
            category: category,
            confirmedAt: confirmedAt
        )
        try modelContext.save()
        reload()
    }

    func confirmReadyAppCaptureSessions(
        ids: Set<UUID>,
        category: LifeCategory,
        confirmedAt: Date = .now
    ) throws {
        let pendingSessions = try fetchAppCaptureSessions().filter {
            ids.contains($0.id) && $0.state == .ready
        }

        for pending in pendingSessions {
            guard let endTime = pending.endAt, endTime > pending.startAt else {
                continue
            }
            try stageAppCaptureConfirmation(
                pending,
                title: pending.titleSnapshot,
                startTime: pending.startAt,
                endTime: endTime,
                category: category,
                confirmedAt: confirmedAt
            )
        }

        try modelContext.save()
        reload()
    }

    func deleteAppCaptureReviewSessions(ids: Set<UUID>) throws {
        try AppCaptureReconciler.deleteReviewSessions(
            ids: ids,
            in: modelContext
        )
        reload()
    }

    func purgeExpiredAppCaptureReviews(at date: Date = .now) {
        do {
            try AppCaptureReconciler.purgeExpiredReviewSessions(
                in: modelContext,
                at: date
            )
        } catch {
            assertionFailure("Unable to remove expired App Capture reviews: \(error)")
        }
    }

    func addProjectProgressEntry(
        for linkedItemSelection: LinkedTimeBlockItemSelection?,
        text: String,
        at date: Date
    ) {
        guard stageProjectProgressEntry(
            for: linkedItemSelection,
            text: text,
            at: date
        ) else {
            return
        }
        saveAndReload()
    }

    func createTinyTask(
        title: String,
        targetDate: Date?,
        targetTime: Date?,
        remindAt: Date? = nil,
        isHighImportance: Bool = false,
        rangeStartDate: Date? = nil,
        rangeStartTime: Date? = nil
    ) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return
        }

        let id = UUID()
        let normalizedDate = Self.normalizedTinyTaskDate(targetDate)
        let reminderIdentifier = memoReminderNotificationIdentifier(for: id, remindAt: remindAt)
        modelContext.insert(
            PersistedTinyTaskItem(
                id: id,
                title: trimmedTitle,
                targetDate: normalizedDate,
                rangeStartDate: Self.normalizedTinyTaskDate(rangeStartDate),
                targetTime: Self.normalizedTinyTaskTime(targetTime, on: normalizedDate),
                rangeStartTime: Self.normalizedTinyTaskTime(
                    rangeStartTime,
                    on: Self.normalizedTinyTaskDate(rangeStartDate)
                ),
                remindAt: remindAt,
                reminderNotificationIdentifier: reminderIdentifier,
                isHighImportance: isHighImportance,
                sortOrder: nextTinyTaskSortOrder()
            )
        )
        saveAndReload()
        scheduleMemoReminderIfNeeded(
            taskId: id,
            title: trimmedTitle,
            remindAt: remindAt,
            identifier: reminderIdentifier
        )
    }

    func addDeadline(_ deadline: DeadlineItem) {
        let reminderSchedule = deadlineReminderSchedule(for: deadline)

        modelContext.insert(
            PersistedDeadlineItem(
                id: deadline.id,
                title: deadline.title,
                dueDate: deadline.dueDate,
                categoryId: deadline.category.id,
                note: deadline.note,
                isCompleted: deadline.isCompleted,
                createdAt: deadline.createdAt,
                repeatRuleRawValue: deadline.repeatRule.rawValue,
                completedOccurrenceDueDateValues: deadline.completedOccurrenceDueDateValues,
                excludedOccurrenceDueDateValues: deadline.excludedOccurrenceDueDateValues,
                repeatEndDate: deadline.repeatEndDate,
                customRepeatInterval: deadline.normalizedCustomRepeatInterval,
                customRepeatUnitRawValue: deadline.customRepeatUnit.rawValue,
                customRepeatWeekdayValues: deadline.customWeekdayValues(calendar: .current),
                customRepeatMonthDayValues: deadline.customMonthDayValues(calendar: .current),
                remindAt: deadline.remindAt,
                reminderNotificationIdentifier: reminderSchedule?.identifier,
                reminderScopeRaw: normalizedDeadlineReminderScope(for: deadline).rawValue,
                reminderOccurrenceDate: normalizedDeadlineReminderOccurrenceDate(for: deadline)
            )
        )
        saveAndReload()
        scheduleDeadlineReminderIfNeeded(
            deadlineId: deadline.id,
            title: deadline.title,
            schedule: reminderSchedule
        )
    }

    func scheduledEvent(id: UUID) -> ScheduledEvent? {
        scheduledEvents.first { $0.id == id }
    }

    /// Sessions that logged a plan occurrence whose planned time overlaps
    /// `interval`, sorted by actual start then end.
    func actualSessionsWithPlannedOccurrence(overlapping interval: DateInterval) -> [ActualSession] {
        access(keyPath: \.sessionsRevision)
        return cachedSessions(for: .plannedOverlap(start: interval.start, end: interval.end))
    }

    /// Sessions that logged a plan occurrence starting in `interval`.
    func actualSessionsLoggingPlans(startingIn interval: DateInterval) -> [ActualSession] {
        access(keyPath: \.sessionsRevision)
        return cachedSessions(for: .loggedLinks(start: interval.start, end: interval.end))
    }

    /// Every session linked to one task, sorted by start then end.
    func actualSessions(linkedTaskKind kind: String, linkedTaskId id: String) -> [ActualSession] {
        access(keyPath: \.sessionsRevision)
        return cachedSessions(for: .linkedTask(kind: kind, id: id))
    }

    func actualSession(id: UUID) -> ActualSession? {
        access(keyPath: \.sessionsRevision)
        return cachedSessions(for: .byID(id)).first
    }

    func deadline(id: UUID) -> DeadlineItem? {
        deadlines.first { $0.id == id }
    }

    func updateScheduledEvent(_ event: ScheduledEvent) {
        guard let storedEvent = persistedScheduledEvent(id: event.id) else {
            return
        }

        storedEvent.title = event.title
        storedEvent.archivedAt = event.archivedAt
        storedEvent.archivedOccurrenceStartTimeValues = (event.archivedOccurrenceStartTimes ?? []).map(\.timeIntervalSinceReferenceDate)
        storedEvent.categoryId = event.category.id
        storedEvent.startTime = event.startTime
        storedEvent.endTime = event.endTime
        storedEvent.isAllDay = event.isAllDay
        storedEvent.note = event.note
        storedEvent.locationName = event.locationName
        storedEvent.repeatRuleRawValue = event.repeatRule.rawValue
        storedEvent.repeatEndDate = event.repeatEndDate
        storedEvent.excludedOccurrenceStartTimeValues = event.excludedOccurrenceStartTimes.map(\.timeIntervalSinceReferenceDate)
        storedEvent.customRepeatInterval = event.normalizedCustomRepeatInterval
        storedEvent.customRepeatUnitRawValue = event.customRepeatUnit.rawValue
        storedEvent.customRepeatWeekdayValues = event.customWeekdayValues(calendar: .current)
        storedEvent.customRepeatMonthDayValues = event.customMonthDayValues(calendar: .current)
        storedEvent.linkedTaskKindRaw = event.linkedTaskKindRaw
        storedEvent.linkedTaskId = event.linkedTaskId
        storedEvent.linkedTaskTitleSnapshot = event.linkedTaskTitleSnapshot
        storedEvent.linkedTaskCategoryNameSnapshot = event.linkedTaskCategoryNameSnapshot
        storedEvent.linkedTaskDateSnapshot = event.linkedTaskDateSnapshot
        storedEvent.linkedDeadlineOccurrenceDueDate = event.linkedDeadlineOccurrenceDueDate
        saveAndReload()
    }

    /// Archives one occurrence without excluding it from recurrence expansion or Compare.
    @discardableResult
    func setScheduledEventArchived(id: UUID, occurrenceStartTime: Date, archived: Bool) -> Bool {
        guard let event = scheduledEvent(id: id),
              let stored = persistedScheduledEvent(id: id) else { return false }
        let oldDate = stored.archivedAt
        let oldOccurrences = stored.archivedOccurrenceStartTimeValues
        if event.repeatRule.isRepeating {
            let value = occurrenceStartTime.timeIntervalSinceReferenceDate
            stored.archivedOccurrenceStartTimeValues.removeAll { abs($0 - value) < 1 }
            if archived { stored.archivedOccurrenceStartTimeValues.append(value) }
        } else {
            stored.archivedAt = archived ? (oldDate ?? .now) : nil
        }
        do {
            try modelContext.save()
            reload()
            return true
        } catch {
            stored.archivedAt = oldDate
            stored.archivedOccurrenceStartTimeValues = oldOccurrences
            return false
        }
    }

    func deleteScheduledEventOccurrence(id: UUID, occurrenceStartTime: Date) {
        guard let event = scheduledEvent(id: id), event.repeatRule.isRepeating else {
            deleteScheduledEvent(id: id)
            return
        }

        var updatedEvent = event
        if !updatedEvent.excludesOccurrence(startingAt: occurrenceStartTime) {
            updatedEvent.excludedOccurrenceStartTimes.append(occurrenceStartTime)
        }

        updateScheduledEvent(updatedEvent)
    }

    func deleteScheduledEventOccurrencesFrom(id: UUID, occurrenceStartTime: Date) {
        guard let event = scheduledEvent(id: id), event.repeatRule.isRepeating else {
            deleteScheduledEvent(id: id)
            return
        }

        var updatedEvent = event
        updatedEvent.repeatEndDate = occurrenceStartTime
        updateScheduledEvent(updatedEvent)
    }

    func updateScheduledEventOccurrenceOnly(
        id: UUID,
        occurrenceStartTime: Date,
        editedEvent: ScheduledEvent
    ) {
        guard let event = scheduledEvent(id: id), event.repeatRule.isRepeating else {
            updateScheduledEvent(editedEvent)
            return
        }

        var updatedOriginalEvent = event
        if !updatedOriginalEvent.excludesOccurrence(startingAt: occurrenceStartTime) {
            updatedOriginalEvent.excludedOccurrenceStartTimes.append(occurrenceStartTime)
        }

        var detachedEvent = editedEvent
        detachedEvent.id = UUID()
        detachedEvent.repeatRule = .none
        detachedEvent.repeatEndDate = nil
        detachedEvent.excludedOccurrenceStartTimes = []
        detachedEvent.archivedAt = event.isArchived(startingAt: occurrenceStartTime) ? .now : nil
        detachedEvent.archivedOccurrenceStartTimes = nil

        updateScheduledEvent(updatedOriginalEvent)
        addScheduledEvent(detachedEvent)
    }

    func updateScheduledEventOccurrencesFrom(
        id: UUID,
        occurrenceStartTime: Date,
        editedEvent: ScheduledEvent
    ) {
        guard let event = scheduledEvent(id: id), event.repeatRule.isRepeating else {
            updateScheduledEvent(editedEvent)
            return
        }

        var updatedOriginalEvent = event
        updatedOriginalEvent.repeatEndDate = occurrenceStartTime

        var newSeries = editedEvent
        newSeries.id = UUID()
        newSeries.repeatEndDate = nil
        newSeries.excludedOccurrenceStartTimes = []
        let shift = editedEvent.startTime.timeIntervalSince(occurrenceStartTime)
        newSeries.archivedOccurrenceStartTimes = (event.archivedOccurrenceStartTimes ?? [])
            .filter { $0 >= occurrenceStartTime }
            .map { $0.addingTimeInterval(shift) }

        updateScheduledEvent(updatedOriginalEvent)
        addScheduledEvent(newSeries)
    }

    func actualSessionsLinked(to link: ScheduledPlanLink) -> [ActualSession] {
        actualSessionsWithPlannedOccurrence(overlapping: DateInterval(start: link.start.addingTimeInterval(-1), end: link.end.addingTimeInterval(1)))
            .filter { ActualPlanLinkState(session: $0).matches(link) }
    }

    private func validatedPlanLink(_ link: ScheduledPlanLink) throws -> ScheduledPlanLink {
        guard let event = scheduledEvent(id: link.eventID) else { throw TimelineSessionInteractionError.missingRecord }
        guard !event.isAllDay, link.end > link.start else { throw TimelineSessionInteractionError.invalidTime }
        let occurrences = ScheduledEventRecurrence.occurrences(for: event, in: DateInterval(start: link.start.addingTimeInterval(-1), end: link.start.addingTimeInterval(1)))
        guard let occurrence = occurrences.first(where: {
            abs($0.occurrenceStartTime.timeIntervalSince(link.start)) < 1 && abs($0.occurrenceEndTime.timeIntervalSince(link.end)) < 1
        }) else { throw TimelineSessionInteractionError.changedRecord }
        return ScheduledPlanLink(event: event, start: occurrence.occurrenceStartTime, end: occurrence.occurrenceEndTime)
    }

    /// Links existing rows in one save; never inserts or retimes an Actual.
    func associateActualSessions(_ ids: [UUID], with link: ScheduledPlanLink, allowReassignment: Bool = false, replaceSelection: Bool = false) throws -> TimelineAssociationReceipt {
        let canonical = try validatedPlanLink(link)
        let selected = Set(ids)
        let removed = replaceSelection ? actualSessionsLinked(to: canonical).filter { !selected.contains($0.id) }.map(\.id) : []
        var changes: [TimelineAssociationReceipt.Change] = []
        for id in selected.union(removed) {
            guard let stored = persistedActualSession(id: id) else { throw TimelineSessionInteractionError.missingRecord }
            let session = makeActualSession(from: stored)
            let before = ActualPlanLinkState(session: session)
            let after: ActualPlanLinkState
            if selected.contains(id) {
                guard session.endTime > session.startTime else { throw TimelineSessionInteractionError.invalidTime }
                if before.matches(canonical) { continue }
                if before.eventID != nil && !allowReassignment { throw TimelineSessionInteractionError.alreadyLinked(session.title) }
                after = ActualPlanLinkState(link: canonical)
            } else {
                after = ActualPlanLinkState(link: nil)
            }
            changes.append(.init(actualID: id, before: before, after: after))
        }
        try saveAssociationChanges(changes)
        return TimelineAssociationReceipt(changes: changes)
    }

    func unlinkActualSession(_ id: UUID) throws -> TimelineAssociationReceipt {
        guard let stored = persistedActualSession(id: id) else { throw TimelineSessionInteractionError.missingRecord }
        let before = ActualPlanLinkState(session: makeActualSession(from: stored))
        let changes: [TimelineAssociationReceipt.Change] = before.eventID == nil ? [] : [.init(actualID: id, before: before, after: .init(link: nil))]
        try saveAssociationChanges(changes)
        return TimelineAssociationReceipt(changes: changes)
    }

    func undoActualAssociation(_ receipt: TimelineAssociationReceipt) throws {
        try saveAssociationChanges(receipt.changes.map { .init(actualID: $0.actualID, before: $0.after, after: $0.before) })
    }

    private func applyPlanLink(_ state: ActualPlanLinkState, to session: PersistedActualSession) {
        session.linkedScheduledEventId = state.eventID
        session.plannedOccurrenceStartTime = state.start
        session.plannedOccurrenceEndTime = state.end
        session.plannedTitleSnapshot = state.title
        session.plannedCategoryNameSnapshot = state.categoryName
        session.plannedLocationSnapshot = state.location
        session.plannedNoteSnapshot = state.note
    }

    private func associationModels(_ changes: [TimelineAssociationReceipt.Change]) throws -> [PersistedActualSession] {
        try changes.map { change in
            guard let stored = persistedActualSession(id: change.actualID) else { throw TimelineSessionInteractionError.missingRecord }
            guard ActualPlanLinkState(session: makeActualSession(from: stored)) == change.before else { throw TimelineSessionInteractionError.changedRecord }
            return stored
        }
    }

    private func saveAssociationChanges(_ changes: [TimelineAssociationReceipt.Change]) throws {
        guard !changes.isEmpty else { return }
        let models = try associationModels(changes)
        for (model, change) in zip(models, changes) { applyPlanLink(change.after, to: model) }
        do { try modelContext.save(); reload() }
        catch {
            for (model, change) in zip(models, changes) { applyPlanLink(change.before, to: model) }
            throw TimelineSessionInteractionError.saveFailed
        }
    }

    func moveTimelineSession(_ source: TimelineSessionReference, to start: Date) throws -> TimelineMoveReceipt {
        guard source.duration > 0 else { throw TimelineSessionInteractionError.invalidTime }
        var moved = source
        moved.start = start
        moved.end = start.addingTimeInterval(source.duration)
        if source.kind == .actual {
            guard let stored = persistedActualSession(id: source.sourceID) else { throw TimelineSessionInteractionError.missingRecord }
            guard abs(stored.startTime.timeIntervalSince(source.start)) < 0.001, abs(stored.endTime.timeIntervalSince(source.end)) < 0.001 else { throw TimelineSessionInteractionError.changedRecord }
            if start == source.start { return .init(source: source, moved: moved) }
            stored.startTime = moved.start
            stored.endTime = moved.end
            do { try modelContext.save(); reload() }
            catch { stored.startTime = source.start; stored.endTime = source.end; throw TimelineSessionInteractionError.saveFailed }
            return .init(source: source, moved: moved)
        }
        guard let event = scheduledEvent(id: source.sourceID), let stored = persistedScheduledEvent(id: source.sourceID) else { throw TimelineSessionInteractionError.missingRecord }
        let oldLink = try validatedPlanLink(ScheduledPlanLink(event: event, start: source.start, end: source.end))
        if start == source.start { return .init(source: source, moved: moved) }
        let linkedActuals = actualSessionsLinked(to: oldLink)
        let models = try associationModels(linkedActuals.map {
            let state = ActualPlanLinkState(session: $0)
            return .init(actualID: $0.id, before: state, after: state)
        })
        let oldExclusions = stored.excludedOccurrenceStartTimeValues
        let oldStart = stored.startTime, oldEnd = stored.endTime
        var detached: ScheduledEvent?
        var inserted: PersistedScheduledEvent?
        if event.repeatRule.isRepeating {
            var copy = event
            copy.id = UUID(); copy.startTime = moved.start; copy.endTime = moved.end
            copy.repeatRule = .none; copy.repeatEndDate = nil; copy.excludedOccurrenceStartTimes = []
            copy.archivedAt = event.isArchived(startingAt: source.start) ? .now : nil
            copy.archivedOccurrenceStartTimes = nil
            stored.excludedOccurrenceStartTimeValues.append(source.start.timeIntervalSinceReferenceDate)
            inserted = insertScheduledEvent(copy)
            detached = copy
            moved.sourceID = copy.id
        } else { stored.startTime = moved.start; stored.endTime = moved.end }
        let newLink = ScheduledPlanLink(event: detached ?? event, start: moved.start, end: moved.end)
        let changes = linkedActuals.map { TimelineAssociationReceipt.Change(actualID: $0.id, before: ActualPlanLinkState(session: $0), after: ActualPlanLinkState(link: newLink)) }
        for (model, change) in zip(models, changes) { applyPlanLink(change.after, to: model) }
        do { try modelContext.save(); reload() }
        catch {
            stored.startTime = oldStart; stored.endTime = oldEnd; stored.excludedOccurrenceStartTimeValues = oldExclusions
            if let inserted { modelContext.delete(inserted) }
            for (model, change) in zip(models, changes) { applyPlanLink(change.before, to: model) }
            throw TimelineSessionInteractionError.saveFailed
        }
        return .init(source: source, moved: moved, detachedPlan: detached.flatMap { scheduledEvent(id: $0.id) }, associationChanges: changes)
    }

    func undoTimelineMove(_ receipt: TimelineMoveReceipt) throws {
        let source = receipt.source, moved = receipt.moved
        let reverse = receipt.associationChanges.map { TimelineAssociationReceipt.Change(actualID: $0.actualID, before: $0.after, after: $0.before) }
        let models = try associationModels(reverse)
        if source.kind == .actual {
            guard let stored = persistedActualSession(id: source.sourceID) else { throw TimelineSessionInteractionError.missingRecord }
            guard stored.startTime == moved.start && stored.endTime == moved.end else { throw TimelineSessionInteractionError.changedRecord }
            stored.startTime = source.start; stored.endTime = source.end
            do { try modelContext.save(); reload() }
            catch { stored.startTime = moved.start; stored.endTime = moved.end; throw TimelineSessionInteractionError.saveFailed }
            return
        }
        guard let original = persistedScheduledEvent(id: source.sourceID), let current = persistedScheduledEvent(id: moved.sourceID), current.startTime == moved.start, current.endTime == moved.end else { throw TimelineSessionInteractionError.changedRecord }
        guard let currentEvent = scheduledEvent(id: moved.sourceID) else { throw TimelineSessionInteractionError.changedRecord }
        let currentLink = ScheduledPlanLink(event: currentEvent, start: moved.start, end: moved.end)
        guard Set(actualSessionsLinked(to: currentLink).map(\.id)) == Set(receipt.associationChanges.map(\.actualID)) else { throw TimelineSessionInteractionError.changedRecord }
        let exclusions = original.excludedOccurrenceStartTimeValues
        if let detached = receipt.detachedPlan {
            guard scheduledEvent(id: detached.id) == detached else { throw TimelineSessionInteractionError.changedRecord }
            original.excludedOccurrenceStartTimeValues.removeAll { abs($0 - source.start.timeIntervalSinceReferenceDate) < 1 }
            modelContext.delete(current)
        } else { original.startTime = source.start; original.endTime = source.end }
        for (model, change) in zip(models, reverse) { applyPlanLink(change.after, to: model) }
        do { try modelContext.save(); reload() }
        catch {
            original.excludedOccurrenceStartTimeValues = exclusions
            if receipt.detachedPlan != nil { modelContext.insert(current) }
            else { original.startTime = moved.start; original.endTime = moved.end }
            for (model, change) in zip(models, reverse) { applyPlanLink(change.before, to: model) }
            throw TimelineSessionInteractionError.saveFailed
        }
    }

    func updateActualSession(_ session: ActualSession) {
        guard let storedSession = persistedActualSession(id: session.id) else {
            return
        }

        storedSession.title = session.title
        storedSession.categoryId = session.category.id
        storedSession.startTime = session.startTime
        storedSession.endTime = session.endTime
        storedSession.note = session.note
        storedSession.locationName = session.locationName
        storedSession.linkedScheduledEventId = session.linkedScheduledEventId
        storedSession.plannedOccurrenceStartTime = session.plannedOccurrenceStartTime
        storedSession.plannedOccurrenceEndTime = session.plannedOccurrenceEndTime
        storedSession.plannedTitleSnapshot = session.plannedTitleSnapshot
        storedSession.plannedCategoryNameSnapshot = session.plannedCategoryNameSnapshot
        storedSession.plannedLocationSnapshot = session.plannedLocationSnapshot
        storedSession.plannedNoteSnapshot = session.plannedNoteSnapshot
        storedSession.linkedTaskKindRaw = session.linkedTaskKindRaw
        storedSession.linkedTaskId = session.linkedTaskId
        storedSession.linkedTaskTitleSnapshot = session.linkedTaskTitleSnapshot
        storedSession.linkedTaskCategoryNameSnapshot = session.linkedTaskCategoryNameSnapshot
        storedSession.linkedTaskDateSnapshot = session.linkedTaskDateSnapshot
        storedSession.linkedDeadlineOccurrenceDueDate = session.linkedDeadlineOccurrenceDueDate
        storedSession.originRawValue = session.originRawValue
        storedSession.offTaskJSON = session.offTask?.normalized(duration: session.endTime.timeIntervalSince(session.startTime))?.storedValue
        saveAndReload()
    }

    /// Updates just this annotation, preserving details that may have changed
    /// since the detail page was opened.
    func setActualOffTask(id: UUID, configuration: ActualOffTask?) throws {
        guard let stored = persistedActualSession(id: id) else { throw TimelineSessionInteractionError.missingRecord }
        let duration = stored.endTime.timeIntervalSince(stored.startTime)
        guard configuration?.isValid(duration: duration) != false else { throw TimelineSessionInteractionError.invalidTime }
        let previous = stored.offTaskJSON
        stored.offTaskJSON = configuration?.normalized(duration: duration)?.storedValue
        do { try modelContext.save() }
        catch {
            stored.offTaskJSON = previous
            throw TimelineSessionInteractionError.saveFailed
        }
        reload()
    }

    func updateDeadline(_ deadline: DeadlineItem) {
        guard let storedDeadline = persistedDeadline(id: deadline.id) else {
            return
        }

        cancelDeadlineReminderIfNeeded(storedDeadline.reminderNotificationIdentifier)
        let reminderSchedule = deadlineReminderSchedule(for: deadline)

        storedDeadline.title = deadline.title
        storedDeadline.dueDate = deadline.dueDate
        storedDeadline.categoryId = deadline.category.id
        storedDeadline.note = deadline.note
        storedDeadline.isCompleted = deadline.isCompleted
        storedDeadline.createdAt = deadline.createdAt
        storedDeadline.repeatRuleRawValue = deadline.repeatRule.rawValue
        storedDeadline.completedOccurrenceDueDateValues = deadline.completedOccurrenceDueDateValues
        storedDeadline.excludedOccurrenceDueDateValues = deadline.excludedOccurrenceDueDateValues
        storedDeadline.repeatEndDate = deadline.repeatEndDate
        storedDeadline.customRepeatInterval = deadline.normalizedCustomRepeatInterval
        storedDeadline.customRepeatUnitRawValue = deadline.customRepeatUnit.rawValue
        storedDeadline.customRepeatWeekdayValues = deadline.customWeekdayValues(calendar: .current)
        storedDeadline.customRepeatMonthDayValues = deadline.customMonthDayValues(calendar: .current)
        storedDeadline.remindAt = deadline.remindAt
        storedDeadline.reminderNotificationIdentifier = reminderSchedule?.identifier
        storedDeadline.reminderScopeRaw = normalizedDeadlineReminderScope(for: deadline).rawValue
        storedDeadline.reminderOccurrenceDate = normalizedDeadlineReminderOccurrenceDate(for: deadline)
        saveAndReload()
        scheduleDeadlineReminderIfNeeded(
            deadlineId: deadline.id,
            title: deadline.title,
            schedule: reminderSchedule
        )
    }

    func toggleDeadlineCompletion(_ deadline: DeadlineItem) {
        guard let storedDeadline = persistedDeadline(id: deadline.id) else {
            return
        }

        let repeatRule = DeadlineRepeatRule(rawValue: storedDeadline.repeatRuleRawValue ?? "")
            ?? .none

        guard repeatRule.isRepeating else {
            let isCompleting = !storedDeadline.isCompleted
            if isCompleting {
                cancelDeadlineReminderIfNeeded(storedDeadline.reminderNotificationIdentifier)
                storedDeadline.reminderNotificationIdentifier = nil
            }

            storedDeadline.isCompleted.toggle()
            saveAndReload()
            return
        }

        let occurrenceValue = deadline.dueDate.timeIntervalSinceReferenceDate
        cancelDeadlineReminderIfNeeded(storedDeadline.reminderNotificationIdentifier)

        if storedDeadline.completedOccurrenceDueDateValues.contains(occurrenceValue) {
            storedDeadline.completedOccurrenceDueDateValues.removeAll { $0 == occurrenceValue }
        } else {
            storedDeadline.completedOccurrenceDueDateValues.append(occurrenceValue)
        }

        saveAndReload()
        rescheduleDeadlineReminderIfNeeded(deadlineId: storedDeadline.id)
    }

    func deleteDeadlineOccurrence(_ deadline: DeadlineItem) {
        deleteDeadlineOccurrence(id: deadline.id, occurrenceDueDate: deadline.dueDate)
    }

    func deleteDeadlineOccurrence(id: UUID, occurrenceDueDate: Date) {
        guard let storedDeadline = persistedDeadline(id: id) else {
            return
        }

        let repeatRule = DeadlineRepeatRule(rawValue: storedDeadline.repeatRuleRawValue ?? "")
            ?? .none

        guard repeatRule.isRepeating else {
            cancelDeadlineReminderIfNeeded(storedDeadline.reminderNotificationIdentifier)
            modelContext.delete(storedDeadline)
            saveAndReload()
            return
        }

        let occurrenceValue = occurrenceDueDate.timeIntervalSinceReferenceDate
        cancelDeadlineReminderIfNeeded(storedDeadline.reminderNotificationIdentifier)

        if !storedDeadline.excludedOccurrenceDueDateValues.contains(occurrenceValue) {
            storedDeadline.excludedOccurrenceDueDateValues.append(occurrenceValue)
        }

        storedDeadline.completedOccurrenceDueDateValues.removeAll { $0 == occurrenceValue }
        saveAndReload()
        rescheduleDeadlineReminderIfNeeded(deadlineId: storedDeadline.id)
    }

    func deleteDeadlineOccurrencesFrom(_ deadline: DeadlineItem) {
        deleteDeadlineOccurrencesFrom(id: deadline.id, occurrenceDueDate: deadline.dueDate)
    }

    func deleteDeadlineOccurrencesFrom(id: UUID, occurrenceDueDate: Date) {
        guard let storedDeadline = persistedDeadline(id: id) else {
            return
        }

        let repeatRule = DeadlineRepeatRule(rawValue: storedDeadline.repeatRuleRawValue ?? "")
            ?? .none

        guard repeatRule.isRepeating else {
            cancelDeadlineReminderIfNeeded(storedDeadline.reminderNotificationIdentifier)
            modelContext.delete(storedDeadline)
            saveAndReload()
            return
        }

        cancelDeadlineReminderIfNeeded(storedDeadline.reminderNotificationIdentifier)
        storedDeadline.repeatEndDate = occurrenceDueDate
        saveAndReload()
        rescheduleDeadlineReminderIfNeeded(deadlineId: storedDeadline.id)
    }

    func updateDeadlineOccurrenceOnly(
        id: UUID,
        occurrenceDueDate: Date,
        editedDeadline: DeadlineItem
    ) {
        guard let deadline = deadline(id: id), deadline.repeatRule.isRepeating else {
            updateDeadline(editedDeadline)
            return
        }

        let occurrenceValue = occurrenceDueDate.timeIntervalSinceReferenceDate
        var updatedOriginalDeadline = deadline

        if !updatedOriginalDeadline.excludedOccurrenceDueDateValues.contains(occurrenceValue) {
            updatedOriginalDeadline.excludedOccurrenceDueDateValues.append(occurrenceValue)
        }
        updatedOriginalDeadline.completedOccurrenceDueDateValues.removeAll { $0 == occurrenceValue }

        var detachedDeadline = editedDeadline
        detachedDeadline.id = UUID()
        detachedDeadline.createdAt = .now
        detachedDeadline.repeatRule = .none
        detachedDeadline.completedOccurrenceDueDateValues = []
        detachedDeadline.excludedOccurrenceDueDateValues = []
        detachedDeadline.repeatEndDate = nil
        detachedDeadline.customRepeatInterval = 1
        detachedDeadline.customRepeatUnitRawValue = CustomRepeatUnit.week.rawValue
        detachedDeadline.customRepeatWeekdayValues = []
        detachedDeadline.customRepeatMonthDayValues = []
        detachedDeadline.reminderScope = .none
        detachedDeadline.reminderOccurrenceDate = nil

        updateDeadline(updatedOriginalDeadline)
        addDeadline(detachedDeadline)
    }

    func updateDeadlineOccurrencesFrom(
        id: UUID,
        occurrenceDueDate: Date,
        editedDeadline: DeadlineItem
    ) {
        guard let deadline = deadline(id: id), deadline.repeatRule.isRepeating else {
            updateDeadline(editedDeadline)
            return
        }

        var updatedOriginalDeadline = deadline
        updatedOriginalDeadline.repeatEndDate = occurrenceDueDate

        var newSeries = editedDeadline
        newSeries.id = UUID()
        newSeries.createdAt = .now
        newSeries.isCompleted = false
        newSeries.completedOccurrenceDueDateValues = []
        newSeries.excludedOccurrenceDueDateValues = []
        newSeries.repeatEndDate = nil
        if newSeries.reminderScope == .singleOccurrence, newSeries.reminderOccurrenceDate == nil {
            newSeries.reminderOccurrenceDate = newSeries.dueDate
        }

        updateDeadline(updatedOriginalDeadline)
        addDeadline(newSeries)
    }

    func updateTinyTask(
        id: UUID,
        title: String,
        targetDate: Date?,
        targetTime: Date?,
        remindAt: Date? = nil,
        isHighImportance: Bool = false,
        rangeStartDate: Date? = nil,
        rangeStartTime: Date? = nil
    ) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty,
              let storedTask = persistedTinyTask(id: id)
        else {
            return
        }

        cancelMemoReminderIfNeeded(storedTask.reminderNotificationIdentifier)
        let normalizedDate = Self.normalizedTinyTaskDate(targetDate)
        let reminderIdentifier = memoReminderNotificationIdentifier(for: storedTask.id, remindAt: remindAt)
        storedTask.title = trimmedTitle
        storedTask.targetDate = normalizedDate
        storedTask.rangeStartDate = Self.normalizedTinyTaskDate(rangeStartDate)
        storedTask.targetTime = Self.normalizedTinyTaskTime(targetTime, on: normalizedDate)
        storedTask.rangeStartTime = Self.normalizedTinyTaskTime(
            rangeStartTime,
            on: storedTask.rangeStartDate
        )
        storedTask.remindAt = remindAt
        storedTask.reminderNotificationIdentifier = reminderIdentifier
        storedTask.isHighImportance = isHighImportance
        saveAndReload()
        scheduleMemoReminderIfNeeded(
            taskId: storedTask.id,
            title: trimmedTitle,
            remindAt: remindAt,
            identifier: reminderIdentifier
        )
    }

    func deleteScheduledEvent(id: UUID) {
        guard let storedEvent = persistedScheduledEvent(id: id) else {
            return
        }

        modelContext.delete(storedEvent)
        saveAndReload()
    }

    func deleteActualSession(id: UUID) {
        guard let storedSession = persistedActualSession(id: id) else {
            return
        }

        modelContext.delete(storedSession)
        saveAndReload()
    }

    func deleteDeadline(id: UUID) {
        guard let storedDeadline = persistedDeadline(id: id) else {
            return
        }

        cancelDeadlineReminderIfNeeded(storedDeadline.reminderNotificationIdentifier)
        modelContext.delete(storedDeadline)
        saveAndReload()
    }

    func toggleTinyTaskCompleted(id: UUID) {
        guard let storedTask = persistedTinyTask(id: id) else {
            return
        }

        let isCompleting = storedTask.completedAt == nil
        var reminderToSchedule: (title: String, remindAt: Date?, identifier: String?)?

        if isCompleting {
            cancelMemoReminderIfNeeded(storedTask.reminderNotificationIdentifier)
            storedTask.completedAt = .now
            storedTask.reminderNotificationIdentifier = nil
        } else {
            storedTask.completedAt = nil
            let reminderIdentifier = memoReminderNotificationIdentifier(
                for: storedTask.id,
                remindAt: storedTask.remindAt
            )
            storedTask.reminderNotificationIdentifier = reminderIdentifier
            reminderToSchedule = (storedTask.title, storedTask.remindAt, reminderIdentifier)
        }

        saveAndReload()

        if let reminderToSchedule {
            scheduleMemoReminderIfNeeded(
                taskId: id,
                title: reminderToSchedule.title,
                remindAt: reminderToSchedule.remindAt,
                identifier: reminderToSchedule.identifier
            )
        }
    }

    func deleteTinyTask(id: UUID) {
        guard let storedTask = persistedTinyTask(id: id) else {
            return
        }

        cancelMemoReminderIfNeeded(storedTask.reminderNotificationIdentifier)
        storedTask.isArchived = true
        storedTask.reminderNotificationIdentifier = nil
        saveAndReload()
    }

    func toggleDeadlineCompletion(id: UUID) {
        guard let storedDeadline = persistedDeadline(id: id) else {
            return
        }

        let isCompleting = !storedDeadline.isCompleted
        if isCompleting {
            cancelDeadlineReminderIfNeeded(storedDeadline.reminderNotificationIdentifier)
            storedDeadline.reminderNotificationIdentifier = nil
        }

        storedDeadline.isCompleted.toggle()
        saveAndReload()
    }

    /// Deletes every record in both stores. Synced records propagate through CloudKit,
    /// so this wipes all devices on the account, not just this one.
    func eraseAllData() {
        do {
            try deleteAll(PersistedHabitEntry.self)
            try deleteAll(PersistedHabit.self)
            try deleteAll(PersistedPendingAppSession.self)
            try deleteAll(PersistedAppCaptureEvent.self)
            try deleteAll(PersistedAppCaptureTemplate.self)
            try deleteAll(PersistedPersonalTaskProgressEntry.self)
            try deleteAll(PersistedPersonalTaskItem.self)
            try deleteAll(PersistedTinyTaskItem.self)
            try deleteAll(PersistedFocusItem.self)
            try deleteAll(PersistedActiveTimer.self)
            try deleteAll(PersistedActualSession.self)
            try deleteAll(PersistedScheduledEvent.self)
            try deleteAll(PersistedDeadlineItem.self)
            try deleteAll(PersistedMatrixTransition.self)
            try deleteAll(PersistedMatrixItem.self)
            try deleteAll(PersistedMatrixRow.self)
            try deleteAll(PersistedMatrixPeriod.self)
            try deleteAll(PersistedMatrix.self)
            try deleteAll(PersistedDeadlineCategory.self)
            try deleteAll(PersistedLifeCategory.self)
            try modelContext.save()
        } catch {
            assertionFailure("Unable to erase all data: \(error)")
            reload()
            return
        }

        seedDefaultCategoriesIfNeeded()
        seedDefaultDeadlineCategoriesIfNeeded()
        reload()
    }

    private func reload() {
        let storedCategories = fetchLifeCategories()
        categories = storedCategories.map { category in
            lifeCategory(from: category, in: storedCategories)
        }

        let categoryLookup = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        let fallbackCategory = categories.first { $0.name == "Other" }
            ?? categories.first
            ?? Self.defaultCategories().last!
        sessionCategoryLookup = categoryLookup
        sessionFallbackCategory = fallbackCategory

        scheduledEvents = fetchScheduledEvents().map { event in
            ScheduledEvent(
                id: event.id,
                title: event.title,
                category: categoryLookup[event.categoryId] ?? fallbackCategory,
                startTime: event.startTime,
                endTime: event.endTime,
                isAllDay: event.isAllDay,
                note: event.note,
                locationName: event.locationName,
                repeatRule: EventRepeatRule(rawValue: event.repeatRuleRawValue ?? "")
                    ?? .none,
                repeatEndDate: event.repeatEndDate,
                excludedOccurrenceStartTimes: event.excludedOccurrenceStartTimeValues.map {
                    Date(timeIntervalSinceReferenceDate: $0)
                },
                customRepeatInterval: event.customRepeatInterval,
                customRepeatUnitRawValue: event.customRepeatUnitRawValue
                    ?? CustomRepeatUnit.week.rawValue,
                customRepeatWeekdayValues: event.customRepeatWeekdayValues,
                customRepeatMonthDayValues: event.customRepeatMonthDayValues,
                linkedTaskKindRaw: event.linkedTaskKindRaw,
                linkedTaskId: event.linkedTaskId,
                linkedTaskTitleSnapshot: event.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: event.linkedTaskCategoryNameSnapshot,
                linkedTaskDateSnapshot: event.linkedTaskDateSnapshot,
                linkedDeadlineOccurrenceDueDate: event.linkedDeadlineOccurrenceDueDate,
                archivedAt: event.archivedAt,
                archivedOccurrenceStartTimes: event.archivedOccurrenceStartTimeValues.map { Date(timeIntervalSinceReferenceDate: $0) }
            )
        }

        let taskDeadlineCategories = taskDeadlineCategories(from: storedCategories)
        deadlineCategories = taskDeadlineCategories

        let storedDeadlineCategories = fetchDeadlineCategories()
        let legacyDeadlineCategories = storedDeadlineCategories.map { category in
            deadlineCategory(from: category, in: storedDeadlineCategories)
        }

        var deadlineCategoryLookup: [UUID: DeadlineCategory] = [:]
        for category in legacyDeadlineCategories {
            deadlineCategoryLookup[category.id] = category
        }
        for category in taskDeadlineCategories {
            deadlineCategoryLookup[category.id] = category
        }

        let fallbackDeadlineCategory = deadlineCategories.first { $0.name == "Other" }
            ?? deadlineCategories.first
            ?? legacyDeadlineCategories.first { $0.name == "Other" }
            ?? legacyDeadlineCategories.first
            ?? Self.defaultDeadlineCategories().last!

        let reloadedDeadlines = fetchDeadlines().map { deadline in
            DeadlineItem(
                id: deadline.id,
                title: deadline.title,
                dueDate: deadline.dueDate,
                category: deadlineCategoryLookup[deadline.categoryId]
                    ?? fallbackDeadlineCategory,
                note: deadline.note,
                isCompleted: deadline.isCompleted,
                createdAt: deadline.createdAt,
                repeatRule: DeadlineRepeatRule(rawValue: deadline.repeatRuleRawValue ?? "")
                    ?? .none,
                completedOccurrenceDueDateValues: deadline.completedOccurrenceDueDateValues,
                excludedOccurrenceDueDateValues: deadline.excludedOccurrenceDueDateValues,
                repeatEndDate: deadline.repeatEndDate,
                customRepeatInterval: deadline.customRepeatInterval,
                customRepeatUnitRawValue: deadline.customRepeatUnitRawValue
                    ?? CustomRepeatUnit.week.rawValue,
                customRepeatWeekdayValues: deadline.customRepeatWeekdayValues,
                customRepeatMonthDayValues: deadline.customRepeatMonthDayValues,
                remindAt: deadline.remindAt,
                reminderNotificationIdentifier: deadline.reminderNotificationIdentifier,
                reminderScopeRaw: deadline.reminderScopeRaw,
                reminderOccurrenceDate: deadline.reminderOccurrenceDate
            )
        }
        .sorted(by: Self.deadlineSort)
        if deadlines != reloadedDeadlines {
            deadlineRevision &+= 1
        }
        deadlines = reloadedDeadlines

        // Re-fetching returns the same @Model instances, which compare equal, and
        // edits saved through another context (the command inbox, a CloudKit
        // import) do not notify their field observers. Compare the persisted
        // fields and force one notification when anything changed.
        let reloadedTinyTasks = fetchTinyTasks()
        let reloadedSignatures = reloadedTinyTasks.map(TinyTaskSignature.init)
        if reloadedSignatures != tinyTaskSignatures {
            tinyTaskSignatures = reloadedSignatures
            withMutation(keyPath: \.tinyTasks) {
                tinyTasks = reloadedTinyTasks
            }
        } else {
            tinyTasks = reloadedTinyTasks
        }
        revalidateSessionQueries()
        updateTimeContext()
        contentRevision &+= 1
        lastReloadedAt = .now
    }

    private func insertActualSession(_ session: ActualSession) {
        modelContext.insert(
            PersistedActualSession(
                id: session.id,
                title: session.title,
                categoryId: session.category.id,
                startTime: session.startTime,
                endTime: session.endTime,
                note: session.note,
                locationName: session.locationName,
                linkedScheduledEventId: session.linkedScheduledEventId,
                plannedOccurrenceStartTime: session.plannedOccurrenceStartTime,
                plannedOccurrenceEndTime: session.plannedOccurrenceEndTime,
                plannedTitleSnapshot: session.plannedTitleSnapshot,
                plannedCategoryNameSnapshot: session.plannedCategoryNameSnapshot,
                plannedLocationSnapshot: session.plannedLocationSnapshot,
                plannedNoteSnapshot: session.plannedNoteSnapshot,
                linkedTaskKindRaw: session.linkedTaskKindRaw,
                linkedTaskId: session.linkedTaskId,
                linkedTaskTitleSnapshot: session.linkedTaskTitleSnapshot,
                linkedTaskCategoryNameSnapshot: session.linkedTaskCategoryNameSnapshot,
                linkedTaskDateSnapshot: session.linkedTaskDateSnapshot,
                linkedDeadlineOccurrenceDueDate: session.linkedDeadlineOccurrenceDueDate,
                originRawValue: session.originRawValue,
                offTaskJSON: session.offTask?.normalized(duration: session.endTime.timeIntervalSince(session.startTime))?.storedValue
            )
        )
    }

    @discardableResult
    private func stageProjectProgressEntry(
        for linkedItemSelection: LinkedTimeBlockItemSelection?,
        text: String,
        at date: Date
    ) -> Bool {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty,
              let linkedItemSelection,
              linkedItemSelection.kind == .project,
              !linkedItemSelection.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let project = persistedPersonalTaskItem(idValue: linkedItemSelection.id),
              PersonalTaskKind(rawValue: project.kindRawValue) == .project,
              !project.isArchived
        else {
            return false
        }

        modelContext.insert(
            PersistedPersonalTaskProgressEntry(
                parentTaskIdValue: project.idValue,
                text: trimmedText,
                createdAt: date,
                updatedAt: date
            )
        )
        project.updatedAt = date
        return true
    }

    private func seedDefaultCategoriesIfNeeded() {
        var storedCategories = fetchLifeCategories()
        var didChange = false

        func existingCategory(
            named name: String,
            parentId: UUID?
        ) -> PersistedLifeCategory? {
            let normalizedName = Self.normalizedCategoryName(name)

            return storedCategories.first { category in
                category.parentId == parentId
                    && Self.normalizedCategoryName(category.name) == normalizedName
            }
        }

        func insertSeed(
            _ seed: LifeCategorySeed,
            parentId: UUID?
        ) {
            let category = PersistedLifeCategory(
                name: seed.name,
                symbolName: seed.symbolName,
                colorName: seed.colorName,
                parentId: parentId,
                sortOrder: seed.sortOrder,
                isGroup: seed.isGroup,
                isTaskCategory: seed.isTaskCategory
            )

            modelContext.insert(category)
            storedCategories.append(category)
            didChange = true
        }

        for seed in Self.defaultLifeCategorySeeds where seed.parentName == nil {
            if existingCategory(named: seed.name, parentId: nil) != nil {
                continue
            }

            insertSeed(seed, parentId: nil)
        }

        for seed in Self.defaultLifeCategorySeeds {
            guard let parentName = seed.parentName,
                  let parent = existingCategory(named: parentName, parentId: nil) else {
                continue
            }

            if existingCategory(named: seed.name, parentId: parent.id) != nil {
                continue
            }

            insertSeed(seed, parentId: parent.id)
        }

        for category in storedCategories {
            let hasChildren = storedCategories.contains { child in
                child.parentId == category.id
            }
            let hasActiveChildren = storedCategories.contains { child in
                child.parentId == category.id && !child.isArchived
            }
            let resolvedIsGroup = LifeCategoryHierarchyPolicy.resolvedIsGroup(
                existingIsGroup: category.isGroup,
                hasChildren: hasChildren
            )
            let resolvedIsArchived = LifeCategoryHierarchyPolicy.resolvedIsArchived(
                existingIsArchived: category.isArchived,
                hasActiveChildren: hasActiveChildren
            )

            if category.isGroup != resolvedIsGroup
                || category.isArchived != resolvedIsArchived {
                category.isGroup = resolvedIsGroup
                category.isArchived = resolvedIsArchived
                category.updatedAt = .now
                didChange = true
            }
        }

        if didChange {
            save()
        }
    }

    private func reconcileDefaultCategoryDuplicatesIfNeeded() {
        do {
            let lifeCategories = try modelContext.fetch(
                FetchDescriptor<PersistedLifeCategory>()
            )
            let deadlineCategories = try modelContext.fetch(
                FetchDescriptor<PersistedDeadlineCategory>()
            )
            var lifeCategoryReplacements: [UUID: UUID] = [:]
            var deadlineCategoryReplacements: [UUID: UUID] = [:]
            var lifeCategoriesToDelete: [PersistedLifeCategory] = []
            var deadlineCategoriesToDelete: [PersistedDeadlineCategory] = []
            var deletedLifeObjects = Set<ObjectIdentifier>()

            func oldestLifeCategory(
                in categories: [PersistedLifeCategory]
            ) -> PersistedLifeCategory? {
                categories.min {
                    if $0.createdAt == $1.createdAt {
                        return $0.id.uuidString < $1.id.uuidString
                    }
                    return $0.createdAt < $1.createdAt
                }
            }

            func recordLifeDuplicates(
                _ matches: [PersistedLifeCategory]
            ) {
                guard matches.count > 1,
                      let canonical = oldestLifeCategory(in: matches)
                else {
                    return
                }

                for duplicate in matches
                where ObjectIdentifier(duplicate) != ObjectIdentifier(canonical) {
                    if duplicate.id != canonical.id {
                        lifeCategoryReplacements[duplicate.id] = canonical.id
                    }
                    deletedLifeObjects.insert(ObjectIdentifier(duplicate))
                    lifeCategoriesToDelete.append(duplicate)
                }
            }

            for seed in Self.defaultLifeCategorySeeds where seed.parentName == nil {
                let normalizedName = Self.normalizedCategoryName(seed.name)
                recordLifeDuplicates(
                    lifeCategories.filter {
                        $0.parentId == nil
                            && Self.normalizedCategoryName($0.name) == normalizedName
                    }
                )
            }

            for category in lifeCategories {
                guard let parentID = category.parentId,
                      let replacementID = lifeCategoryReplacements[parentID]
                else {
                    continue
                }
                category.parentId = replacementID
                category.updatedAt = .now
            }

            for seed in Self.defaultLifeCategorySeeds {
                guard let parentName = seed.parentName else { continue }

                let normalizedParentName = Self.normalizedCategoryName(parentName)
                guard let canonicalParent = oldestLifeCategory(
                    in: lifeCategories.filter {
                        $0.parentId == nil
                            && !deletedLifeObjects.contains(ObjectIdentifier($0))
                            && Self.normalizedCategoryName($0.name) == normalizedParentName
                    }
                ) else {
                    continue
                }

                let normalizedName = Self.normalizedCategoryName(seed.name)
                recordLifeDuplicates(
                    lifeCategories.filter {
                        $0.parentId == canonicalParent.id
                            && Self.normalizedCategoryName($0.name) == normalizedName
                    }
                )
            }

            let defaultDeadlineNames = Set(
                Self.defaultDeadlineCategories().map {
                    Self.normalizedCategoryName($0.name)
                }
            )
            for normalizedName in defaultDeadlineNames {
                let matches = deadlineCategories.filter {
                    $0.parentId == nil
                        && Self.normalizedCategoryName($0.name) == normalizedName
                }
                guard matches.count > 1,
                      let canonical = matches.min(by: {
                          if $0.createdAt == $1.createdAt {
                              return $0.id.uuidString < $1.id.uuidString
                          }
                          return $0.createdAt < $1.createdAt
                      })
                else {
                    continue
                }

                for duplicate in matches
                where ObjectIdentifier(duplicate) != ObjectIdentifier(canonical) {
                    if duplicate.id != canonical.id {
                        deadlineCategoryReplacements[duplicate.id] = canonical.id
                    }
                    deadlineCategoriesToDelete.append(duplicate)
                }
            }

            guard !lifeCategoriesToDelete.isEmpty
                    || !deadlineCategoriesToDelete.isEmpty
            else {
                return
            }

            for category in lifeCategories {
                if let parentID = category.parentId,
                   let replacementID = lifeCategoryReplacements[parentID] {
                    category.parentId = replacementID
                    category.updatedAt = .now
                }
            }
            for category in deadlineCategories {
                if let parentID = category.parentId,
                   let replacementID = deadlineCategoryReplacements[parentID] {
                    category.parentId = replacementID
                    category.updatedAt = .now
                }
            }

            let scheduledEvents = try modelContext.fetch(
                FetchDescriptor<PersistedScheduledEvent>()
            )
            for event in scheduledEvents {
                if let replacementID = lifeCategoryReplacements[event.categoryId] {
                    event.categoryId = replacementID
                }
            }

            let actualSessions = try modelContext.fetch(
                FetchDescriptor<PersistedActualSession>()
            )
            for session in actualSessions {
                if let replacementID = lifeCategoryReplacements[session.categoryId] {
                    session.categoryId = replacementID
                }
            }

            let deadlineItems = try modelContext.fetch(
                FetchDescriptor<PersistedDeadlineItem>()
            )
            for deadline in deadlineItems {
                if let replacementID = lifeCategoryReplacements[deadline.categoryId]
                    ?? deadlineCategoryReplacements[deadline.categoryId] {
                    deadline.categoryId = replacementID
                }
            }

            let templates = try modelContext.fetch(
                FetchDescriptor<PersistedAppCaptureTemplate>()
            )
            for template in templates {
                if let categoryID = template.categoryId,
                   let replacementID = lifeCategoryReplacements[categoryID] {
                    template.categoryId = replacementID
                    template.updatedAt = .now
                }
            }

            let captureEvents = try modelContext.fetch(
                FetchDescriptor<PersistedAppCaptureEvent>()
            )
            for event in captureEvents {
                if let categoryID = event.categoryIdSnapshot,
                   let replacementID = lifeCategoryReplacements[categoryID] {
                    event.categoryIdSnapshot = replacementID
                }
            }

            let pendingSessions = try modelContext.fetch(
                FetchDescriptor<PersistedPendingAppSession>()
            )
            for session in pendingSessions {
                if let categoryID = session.categoryIdSnapshot,
                   let replacementID = lifeCategoryReplacements[categoryID] {
                    session.categoryIdSnapshot = replacementID
                    session.updatedAt = .now
                }
            }

            lifeCategoriesToDelete.forEach(modelContext.delete)
            deadlineCategoriesToDelete.forEach(modelContext.delete)
            try modelContext.save()
        } catch {
            assertionFailure("Unable to reconcile duplicate default categories: \(error)")
        }
    }

    private func seedDefaultDeadlineCategoriesIfNeeded() {
        let existingTopLevelCategories = fetchDeadlineCategories()
            .filter { $0.parentId == nil }
        let existingTopLevelNames = Set(
            existingTopLevelCategories
                .map { Self.normalizedCategoryName($0.name) }
        )
        var didChange = false

        for category in Self.defaultDeadlineCategories() {
            let categoryName = Self.normalizedCategoryName(category.name)
            let defaultIsGroup = Self.defaultDeadlineCategoryGroupNames.contains(categoryName)

            if let existingCategory = existingTopLevelCategories.first(
                where: { Self.normalizedCategoryName($0.name) == categoryName }
            ) {
                if existingCategory.isGroup != defaultIsGroup {
                    existingCategory.isGroup = defaultIsGroup
                    existingCategory.updatedAt = .now
                    didChange = true
                }

                continue
            }

            guard !existingTopLevelNames.contains(categoryName) else {
                continue
            }

            modelContext.insert(
                PersistedDeadlineCategory(
                    id: category.id,
                    name: category.name,
                    symbolName: category.symbolName,
                    colorName: category.colorName,
                    sortOrder: category.sortOrder,
                    parentId: category.parentCategoryId,
                    isGroup: defaultIsGroup
                )
            )
            didChange = true
        }

        if didChange {
            save()
        }
    }

    private func assignIPhoneCategoryToAppCaptureDataIfNeeded() {
        guard let iPhoneCategory = fetchLifeCategories().first(where: {
            Self.normalizedCategoryName($0.name)
                == Self.normalizedCategoryName(AppCaptureDefaults.categoryName)
        }) else {
            return
        }

        do {
            let templates = try modelContext.fetch(
                FetchDescriptor<PersistedAppCaptureTemplate>()
            )
            let pendingSessions = try modelContext.fetch(
                FetchDescriptor<PersistedPendingAppSession>()
            )
            var didChange = false

            for template in templates where template.categoryId == nil {
                template.categoryId = iPhoneCategory.id
                template.updatedAt = .now
                didChange = true
            }

            for pending in pendingSessions
            where pending.categoryIdSnapshot == nil && pending.state != .confirmed {
                pending.categoryIdSnapshot = iPhoneCategory.id
                pending.updatedAt = .now
                didChange = true
            }

            if didChange {
                try modelContext.save()
            }
        } catch {
            assertionFailure("Unable to assign the iPhone App Capture category: \(error)")
        }
    }

    private func fetchLifeCategories() -> [PersistedLifeCategory] {
        do {
            let categories = try modelContext.fetch(FetchDescriptor<PersistedLifeCategory>())
            return categories.sorted {
                if $0.sortOrder == $1.sortOrder {
                    return $0.name < $1.name
                }

                return $0.sortOrder < $1.sortOrder
            }
        } catch {
            assertionFailure("Unable to fetch categories: \(error)")
            return []
        }
    }

    private func fetchScheduledEvents() -> [PersistedScheduledEvent] {
        do {
            let events = try modelContext.fetch(FetchDescriptor<PersistedScheduledEvent>())
            return events.sorted {
                if $0.startTime == $1.startTime {
                    return $0.endTime < $1.endTime
                }

                return $0.startTime < $1.startTime
            }
        } catch {
            assertionFailure("Unable to fetch scheduled events: \(error)")
            return []
        }
    }

    private func fetchDeadlineCategories() -> [PersistedDeadlineCategory] {
        do {
            let categories = try modelContext.fetch(
                FetchDescriptor<PersistedDeadlineCategory>()
            )
            return categories.sorted {
                if $0.sortOrder == $1.sortOrder {
                    return $0.name < $1.name
                }

                return $0.sortOrder < $1.sortOrder
            }
        } catch {
            assertionFailure("Unable to fetch deadline categories: \(error)")
            return []
        }
    }

    private func fetchDeadlines() -> [PersistedDeadlineItem] {
        do {
            return try modelContext.fetch(FetchDescriptor<PersistedDeadlineItem>())
        } catch {
            assertionFailure("Unable to fetch deadlines: \(error)")
            return []
        }
    }

    private func fetchPersonalTaskItems() -> [PersistedPersonalTaskItem] {
        do {
            return try modelContext.fetch(FetchDescriptor<PersistedPersonalTaskItem>())
        } catch {
            assertionFailure("Unable to fetch personal task items: \(error)")
            return []
        }
    }

    private func fetchTinyTasks() -> [PersistedTinyTaskItem] {
        do {
            return try modelContext.fetch(FetchDescriptor<PersistedTinyTaskItem>())
                .sorted(by: Self.tinyTaskSort)
        } catch {
            assertionFailure("Unable to fetch tiny tasks: \(error)")
            return []
        }
    }

    private func persistedScheduledEvent(id: UUID) -> PersistedScheduledEvent? {
        fetchScheduledEvents().first { $0.id == id }
    }

    private func persistedActualSession(id: UUID) -> PersistedActualSession? {
        var descriptor = FetchDescriptor<PersistedActualSession>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    private func fetchAppCaptureSessions() throws -> [PersistedPendingAppSession] {
        try modelContext.fetch(FetchDescriptor<PersistedPendingAppSession>())
    }

    private func stageAppCaptureConfirmation(
        _ pending: PersistedPendingAppSession,
        title: String,
        startTime: Date,
        endTime: Date,
        category: LifeCategory,
        confirmedAt: Date
    ) throws {
        let allActualSessions = try modelContext.fetch(
            FetchDescriptor<PersistedActualSession>()
        )
        var mergeCandidates = allActualSessions.filter { actual in
            let isAppCapture = actual.originRawValue == ActualSessionOrigin.appCapture
                || actual.note == ActualSessionOrigin.legacyAppCaptureNote
            let isSameApp = actual.title.compare(
                title,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) == .orderedSame
            let isWithinMergeRange = actual.startTime
                <= endTime.addingTimeInterval(ActualSessionOrigin.appCaptureMergeGap)
                && actual.endTime
                    >= startTime.addingTimeInterval(-ActualSessionOrigin.appCaptureMergeGap)
            return isAppCapture
                && actual.categoryId == category.id
                && isSameApp
                && isWithinMergeRange
        }

        if let directMatch = allActualSessions.first(where: {
            $0.id == (pending.confirmedActualSessionId ?? pending.id)
        }), !mergeCandidates.contains(where: { $0.id == directMatch.id }) {
            mergeCandidates.append(directMatch)
        }

        let actualSession: PersistedActualSession
        if let canonical = mergeCandidates.min(by: {
            if $0.startTime == $1.startTime {
                return $0.id.uuidString < $1.id.uuidString
            }
            return $0.startTime < $1.startTime
        }) {
            actualSession = canonical
            let mergedStart = min(startTime, mergeCandidates.map(\.startTime).min() ?? startTime)
            let mergedEnd = max(endTime, mergeCandidates.map(\.endTime).max() ?? endTime)
            // Capture confirmation can extend the canonical start and delete
            // other candidates. Preserve each source's absolute drifting time.
            let driftingRanges = mergeCandidates.flatMap { source -> [ActualOffTaskRange] in
                let duration = source.endTime.timeIntervalSince(source.startTime)
                let shift = source.startTime.timeIntervalSince(mergedStart)
                return (ActualOffTask.decode(source.offTaskJSON)?.bands(
                    sessionStart: source.startTime, sessionEnd: source.endTime,
                    visibleStart: source.startTime, visibleEnd: source.endTime) ?? []).map {
                    ActualOffTaskRange(start: shift + $0.start * duration, end: shift + $0.end * duration,
                        intensity: $0.intensity == ActualOffTask.legacyIntensity ? nil : $0.intensity)
                }
            }
            let mergedAnnotation = ActualOffTask(mode: .partial, ranges: driftingRanges)
                .normalized(duration: mergedEnd.timeIntervalSince(mergedStart))
            actualSession.offTaskJSON = mergedAnnotation?.storedValue
            actualSession.title = title
            actualSession.categoryId = category.id
            actualSession.startTime = mergedStart
            actualSession.endTime = mergedEnd
            actualSession.note = nil
            actualSession.originRawValue = ActualSessionOrigin.appCapture

            let mergedIDs = Set(mergeCandidates.map(\.id))
            for other in mergeCandidates where other.id != canonical.id {
                modelContext.delete(other)
            }
            for confirmedPending in try fetchAppCaptureSessions()
            where confirmedPending.confirmedActualSessionId.map(mergedIDs.contains) == true {
                confirmedPending.confirmedActualSessionId = canonical.id
                confirmedPending.updatedAt = confirmedAt
            }
        } else {
            actualSession = PersistedActualSession(
                id: pending.confirmedActualSessionId ?? pending.id,
                title: title,
                categoryId: category.id,
                startTime: startTime,
                endTime: endTime,
                note: nil,
                locationName: nil,
                originRawValue: ActualSessionOrigin.appCapture
            )
            modelContext.insert(actualSession)
        }

        pending.titleSnapshot = title
        pending.categoryIdSnapshot = category.id
        pending.startAt = startTime
        pending.endAt = endTime
        pending.state = .confirmed
        pending.warning = nil
        pending.confirmedActualSessionId = actualSession.id
        pending.confirmedAt = confirmedAt
        pending.updatedAt = confirmedAt
    }

    private func persistedDeadline(id: UUID) -> PersistedDeadlineItem? {
        fetchDeadlines().first { $0.id == id }
    }

    private func persistedPersonalTaskItem(idValue: String) -> PersistedPersonalTaskItem? {
        fetchPersonalTaskItems().first { $0.idValue == idValue }
    }

    private func persistedTinyTask(id: UUID) -> PersistedTinyTaskItem? {
        fetchTinyTasks().first { $0.id == id }
    }

    private func memoReminderNotificationIdentifier(for id: UUID, remindAt: Date?) -> String? {
        guard let remindAt,
              remindAt > Date()
        else {
            return nil
        }

        return "memo-\(id.uuidString)-reminder"
    }

    private func deadlineReminderNotificationIdentifier(for id: UUID) -> String {
        "deadline-\(id.uuidString)-reminder"
    }

    private func normalizedDeadlineReminderScope(for deadline: DeadlineItem) -> DeadlineReminderScope {
        guard deadline.repeatRule.isRepeating,
              deadline.remindAt != nil
        else {
            return .none
        }

        return deadline.reminderScope
    }

    private func normalizedDeadlineReminderOccurrenceDate(for deadline: DeadlineItem) -> Date? {
        guard normalizedDeadlineReminderScope(for: deadline) == .singleOccurrence else {
            return nil
        }

        return deadline.reminderOccurrenceDate ?? deadline.dueDate
    }

    private func deadlineReminderSchedule(
        for deadline: DeadlineItem,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DeadlineReminderSchedule? {
        guard let remindAt = deadline.remindAt else {
            return nil
        }

        let identifier = deadlineReminderNotificationIdentifier(for: deadline.id)

        guard deadline.repeatRule.isRepeating else {
            guard remindAt > now else {
                return nil
            }

            return DeadlineReminderSchedule(
                remindAt: remindAt,
                occurrenceDueDate: deadline.dueDate,
                identifier: identifier
            )
        }

        switch normalizedDeadlineReminderScope(for: deadline) {
        case .none:
            return nil

        case .singleOccurrence:
            let occurrenceDueDate = normalizedDeadlineReminderOccurrenceDate(for: deadline) ?? deadline.dueDate
            guard isDeadlineOccurrenceEligible(deadline, occurrenceDueDate: occurrenceDueDate, calendar: calendar) else {
                return nil
            }

            let option = DeadlineReminderOption.inferred(remindAt: remindAt, dueDate: occurrenceDueDate)
            let reminderDate = option.reminderDate(dueDate: occurrenceDueDate, customDate: remindAt)
            guard reminderDate > now else {
                return nil
            }

            return DeadlineReminderSchedule(
                remindAt: reminderDate,
                occurrenceDueDate: occurrenceDueDate,
                identifier: identifier
            )

        case .series:
            let option = DeadlineReminderOption.inferred(remindAt: remindAt, dueDate: deadline.dueDate)
            return nextEligibleDeadlineReminderSchedule(
                for: deadline,
                option: option,
                customReminderDate: remindAt,
                identifier: identifier,
                now: now,
                calendar: calendar
            )
        }
    }

    private func isDeadlineOccurrenceEligible(
        _ deadline: DeadlineItem,
        occurrenceDueDate: Date,
        calendar: Calendar
    ) -> Bool {
        guard occurrenceDueDate >= deadline.dueDate,
              !deadline.isOccurrenceCompleted(dueAt: occurrenceDueDate),
              !deadline.excludesOccurrence(dueAt: occurrenceDueDate)
        else {
            return false
        }

        if let repeatEndDate = deadline.repeatEndDate, occurrenceDueDate >= repeatEndDate {
            return false
        }

        let interval = DateInterval(
            start: occurrenceDueDate.addingTimeInterval(-1),
            end: occurrenceDueDate.addingTimeInterval(1)
        )

        return DeadlineRecurrence.occurrences(for: deadline, in: interval, calendar: calendar)
            .contains { abs($0.occurrenceDueDate.timeIntervalSince(occurrenceDueDate)) < 1 }
    }

    private func nextEligibleDeadlineReminderSchedule(
        for deadline: DeadlineItem,
        option: DeadlineReminderOption,
        customReminderDate: Date,
        identifier: String,
        now: Date,
        calendar: Calendar
    ) -> DeadlineReminderSchedule? {
        let searchStart = min(deadline.dueDate, now)
        let fallbackEnd = calendar.date(byAdding: .year, value: 20, to: now)
            ?? now.addingTimeInterval(20 * 365 * 24 * 60 * 60)
        let searchEnd = deadline.repeatEndDate.map { min($0, fallbackEnd) } ?? fallbackEnd

        guard searchEnd > searchStart else {
            return nil
        }

        let interval = DateInterval(start: searchStart, end: searchEnd)

        for occurrence in DeadlineRecurrence.occurrences(for: deadline, in: interval, calendar: calendar)
            where !occurrence.isCompleted {
            let reminderDate = option.reminderDate(
                dueDate: occurrence.occurrenceDueDate,
                customDate: customReminderDate
            )

            if reminderDate > now {
                return DeadlineReminderSchedule(
                    remindAt: reminderDate,
                    occurrenceDueDate: occurrence.occurrenceDueDate,
                    identifier: identifier
                )
            }
        }

        return nil
    }

    private func scheduleMemoReminderIfNeeded(
        taskId: UUID,
        title: String,
        remindAt: Date?,
        identifier: String?
    ) {
        guard let remindAt,
              let identifier,
              remindAt > Date()
        else {
            return
        }

        Task { [weak self] in
            let scheduled = await LocalNotificationService.scheduleMemoReminder(
                title: title,
                at: remindAt,
                identifier: identifier
            )

            if !scheduled {
                await MainActor.run {
                    self?.clearMemoReminderIdentifier(taskId: taskId, matching: identifier)
                }
            }
        }
    }

    private func scheduleDeadlineReminderIfNeeded(
        deadlineId: UUID,
        title: String,
        schedule: DeadlineReminderSchedule?
    ) {
        guard let schedule,
              schedule.remindAt > Date()
        else {
            return
        }

        let body = abs(schedule.remindAt.timeIntervalSince(schedule.occurrenceDueDate)) < 60
            ? "\(title) is due now."
            : "\(title) is due soon."

        Task { [weak self] in
            let scheduled = await LocalNotificationService.scheduleLocalReminder(
                identifier: schedule.identifier,
                title: "Deadline reminder",
                body: body,
                at: schedule.remindAt
            )

            if !scheduled {
                await MainActor.run {
                    self?.clearDeadlineReminderIdentifier(deadlineId: deadlineId, matching: schedule.identifier)
                }
            }
        }
    }

    private func rescheduleDeadlineReminderIfNeeded(deadlineId: UUID) {
        guard let deadline = deadline(id: deadlineId),
              let storedDeadline = persistedDeadline(id: deadlineId)
        else {
            return
        }

        let reminderSchedule = deadlineReminderSchedule(for: deadline)
        storedDeadline.reminderNotificationIdentifier = reminderSchedule?.identifier
        saveAndReload()
        scheduleDeadlineReminderIfNeeded(
            deadlineId: deadline.id,
            title: deadline.title,
            schedule: reminderSchedule
        )
    }

    private func cancelMemoReminderIfNeeded(_ identifier: String?) {
        guard let identifier else {
            return
        }

        LocalNotificationService.cancelNotification(identifier: identifier)
    }

    private func cancelDeadlineReminderIfNeeded(_ identifier: String?) {
        guard let identifier else {
            return
        }

        LocalNotificationService.cancelNotification(identifier: identifier)
    }

    private func clearMemoReminderIdentifier(taskId: UUID, matching identifier: String) {
        guard let storedTask = persistedTinyTask(id: taskId),
              storedTask.reminderNotificationIdentifier == identifier
        else {
            return
        }

        storedTask.reminderNotificationIdentifier = nil
        saveAndReload()
    }

    private func clearDeadlineReminderIdentifier(deadlineId: UUID, matching identifier: String) {
        guard let storedDeadline = persistedDeadline(id: deadlineId),
              storedDeadline.reminderNotificationIdentifier == identifier
        else {
            return
        }

        storedDeadline.reminderNotificationIdentifier = nil
        saveAndReload()
    }

    private func deadlineCategory(
        from category: PersistedDeadlineCategory,
        in categories: [PersistedDeadlineCategory]
    ) -> DeadlineCategory {
        let displayName: String
        if let parentId = category.parentId,
           let parent = categories.first(where: { $0.id == parentId }) {
            displayName = "\(parent.name) / \(category.name)"
        } else {
            displayName = category.name
        }

        return DeadlineCategory(
            id: category.id,
            name: displayName,
            symbolName: category.symbolName,
            colorName: category.colorName,
            sortOrder: category.sortOrder,
            parentCategoryId: category.parentId
        )
    }

    private func taskDeadlineCategories(
        from categories: [PersistedLifeCategory]
    ) -> [DeadlineCategory] {
        categories
            .filter { category in
                category.isTaskCategory && !category.isArchived
            }
            .map { category in
                deadlineCategory(from: category, in: categories)
            }
            .sorted {
                if $0.sortOrder == $1.sortOrder {
                    return $0.name < $1.name
                }

                return $0.sortOrder < $1.sortOrder
            }
    }

    private func deadlineCategory(
        from category: PersistedLifeCategory,
        in categories: [PersistedLifeCategory]
    ) -> DeadlineCategory {
        let displayName: String
        if let parentId = category.parentId,
           let parent = categories.first(where: { $0.id == parentId }) {
            displayName = "\(parent.name) / \(category.name)"
        } else {
            displayName = category.name
        }

        return DeadlineCategory(
            id: category.id,
            name: displayName,
            symbolName: category.symbolName,
            colorName: category.colorName,
            sortOrder: category.sortOrder,
            parentCategoryId: category.parentId
        )
    }

    private func lifeCategory(
        from category: PersistedLifeCategory,
        in categories: [PersistedLifeCategory]
    ) -> LifeCategory {
        let parent = category.parentId.flatMap { parentId in
            categories.first(where: { $0.id == parentId })
        }
        let displayName: String
        if let parent {
            displayName = "\(parent.name) / \(category.name)"
        } else {
            displayName = category.name
        }

        return LifeCategory(
            id: category.id,
            name: displayName,
            symbolName: category.symbolName,
            colorName: category.colorName,
            sortOrder: category.sortOrder,
            parentColorName: parent?.colorName
        )
    }

    @discardableResult
    private func saveAndReload() -> Bool {
        let didSave = save()
        reload()
        return didSave
    }

    @discardableResult
    private func save() -> Bool {
        do {
            try modelContext.save()
            return true
        } catch {
            assertionFailure("Unable to save calendar data: \(error)")
            return false
        }
    }

    private func deleteAll<T: PersistentModel>(_ model: T.Type) throws {
        let objects = try modelContext.fetch(FetchDescriptor<T>())
        for object in objects {
            modelContext.delete(object)
        }
    }

    private func nextTinyTaskSortOrder() -> Int {
        (fetchTinyTasks().map(\.sortOrder).max() ?? -1) + 1
    }

    private func events<Event>(
        _ events: [Event],
        intersecting date: Date,
        calendar: Calendar,
        startTime: KeyPath<Event, Date>,
        endTime: KeyPath<Event, Date>
    ) -> [Event] {
        guard let dayInterval = calendar.dateInterval(of: .day, for: date) else {
            return []
        }

        return events.filter { event in
            event[keyPath: startTime] < dayInterval.end
                && event[keyPath: endTime] > dayInterval.start
        }
    }

    private func overlapDuration(itemStart: Date, itemEnd: Date, within interval: DateInterval) -> TimeInterval {
        let clippedStart = max(itemStart, interval.start)
        let clippedEnd = min(itemEnd, interval.end)
        return max(0, clippedEnd.timeIntervalSince(clippedStart))
    }

    private static func deadlineSort(_ lhs: DeadlineItem, _ rhs: DeadlineItem) -> Bool {
        if lhs.isCompleted != rhs.isCompleted {
            return !lhs.isCompleted
        }

        if lhs.dueDate != rhs.dueDate {
            return lhs.dueDate < rhs.dueDate
        }

        return lhs.createdAt < rhs.createdAt
    }

    private static func tinyTaskSort(
        _ lhs: PersistedTinyTaskItem,
        _ rhs: PersistedTinyTaskItem
    ) -> Bool {
        let lhsCompleted = lhs.completedAt != nil
        let rhsCompleted = rhs.completedAt != nil
        if lhsCompleted != rhsCompleted {
            return !lhsCompleted
        }

        switch (lhs.targetDate, rhs.targetDate) {
        case let (lhsDate?, rhsDate?):
            let lhsDay = normalizedTinyTaskDate(lhsDate) ?? lhsDate
            let rhsDay = normalizedTinyTaskDate(rhsDate) ?? rhsDate
            if lhsDay != rhsDay {
                return lhsDay < rhsDay
            }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }

        switch (lhs.targetTime, rhs.targetTime) {
        case let (lhsTime?, rhsTime?):
            if lhsTime != rhsTime {
                return lhsTime < rhsTime
            }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }

        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }

        return lhs.createdAt < rhs.createdAt
    }

    private static func normalizedTinyTaskDate(
        _ date: Date?,
        calendar: Calendar = .current
    ) -> Date? {
        guard let date else {
            return nil
        }

        return calendar.startOfDay(for: date)
    }

    private static func normalizedTinyTaskTime(
        _ time: Date?,
        on targetDate: Date?,
        calendar: Calendar = .current
    ) -> Date? {
        guard let time, let targetDate else {
            return nil
        }

        let components = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(
            bySettingHour: components.hour ?? 0,
            minute: components.minute ?? 0,
            second: 0,
            of: targetDate
        )
    }

    private static func normalizedCategoryName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static let defaultDeadlineCategoryGroupNames: Set<String> = [
        "school",
        "admin",
        "application",
        "personal",
    ]

    private struct LifeCategorySeed {
        var name: String
        var symbolName: String
        var colorName: String
        var sortOrder: Int
        var isGroup: Bool
        var isTaskCategory: Bool
        var parentName: String?
    }

    private static let defaultLifeCategorySeeds: [LifeCategorySeed] = [
        LifeCategorySeed(
            name: "Study",
            symbolName: "book.closed.fill",
            colorName: "blue",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: true,
            parentName: nil
        ),
        LifeCategorySeed(
            name: "Build",
            symbolName: "hammer.fill",
            colorName: "purple",
            sortOrder: 1,
            isGroup: true,
            isTaskCategory: true,
            parentName: nil
        ),
        LifeCategorySeed(
            name: "Projects",
            symbolName: "folder.fill",
            colorName: "purple",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: true,
            parentName: "Build"
        ),
        LifeCategorySeed(
            name: "Flowers",
            symbolName: "camera.macro",
            colorName: "pink",
            sortOrder: 1,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Build"
        ),
        LifeCategorySeed(
            name: "Rest",
            symbolName: "moon.fill",
            colorName: "indigo",
            sortOrder: 2,
            isGroup: true,
            isTaskCategory: false,
            parentName: nil
        ),
        LifeCategorySeed(
            name: "Movie",
            symbolName: "film.fill",
            colorName: "indigo",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Rest"
        ),
        LifeCategorySeed(
            name: "Music",
            symbolName: "music.note",
            colorName: "indigo",
            sortOrder: 1,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Rest"
        ),
        LifeCategorySeed(
            name: "Nap",
            symbolName: "bed.double.fill",
            colorName: "gray",
            sortOrder: 2,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Rest"
        ),
        LifeCategorySeed(
            name: "Admin",
            symbolName: "tray.full.fill",
            colorName: "orange",
            sortOrder: 3,
            isGroup: true,
            isTaskCategory: true,
            parentName: nil
        ),
        LifeCategorySeed(
            name: "Chores",
            symbolName: "house.fill",
            colorName: "orange",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: true,
            parentName: "Admin"
        ),
        LifeCategorySeed(
            name: "Forms",
            symbolName: "doc.text.fill",
            colorName: "orange",
            sortOrder: 1,
            isGroup: false,
            isTaskCategory: true,
            parentName: "Admin"
        ),
        LifeCategorySeed(
            name: "Emails",
            symbolName: "envelope.fill",
            colorName: "orange",
            sortOrder: 2,
            isGroup: false,
            isTaskCategory: true,
            parentName: "Admin"
        ),
        LifeCategorySeed(
            name: "Care",
            symbolName: "heart.fill",
            colorName: "pink",
            sortOrder: 4,
            isGroup: false,
            isTaskCategory: false,
            parentName: nil
        ),
        LifeCategorySeed(
            name: "Connect",
            symbolName: "person.2.fill",
            colorName: "teal",
            sortOrder: 5,
            isGroup: false,
            isTaskCategory: false,
            parentName: nil
        ),
        LifeCategorySeed(
            name: "Body",
            symbolName: "figure.run",
            colorName: "green",
            sortOrder: 6,
            isGroup: true,
            isTaskCategory: false,
            parentName: nil
        ),
        LifeCategorySeed(
            name: "Workout",
            symbolName: "dumbbell.fill",
            colorName: "green",
            sortOrder: 0,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Body"
        ),
        LifeCategorySeed(
            name: "Yoga",
            symbolName: "figure.cooldown",
            colorName: "mint",
            sortOrder: 1,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Body"
        ),
        LifeCategorySeed(
            name: "Stretching / Mobility",
            symbolName: "figure.cooldown",
            colorName: "mint",
            sortOrder: 2,
            isGroup: false,
            isTaskCategory: false,
            parentName: "Body"
        ),
        LifeCategorySeed(
            name: "Other",
            symbolName: "circle.grid.2x2.fill",
            colorName: "gray",
            sortOrder: 7,
            isGroup: false,
            isTaskCategory: true,
            parentName: nil
        ),
        LifeCategorySeed(
            name: AppCaptureDefaults.categoryName,
            symbolName: AppCaptureDefaults.categorySymbolName,
            colorName: AppCaptureDefaults.categoryColorName,
            sortOrder: 8,
            isGroup: false,
            isTaskCategory: false,
            parentName: nil
        ),
    ]

    private static func defaultCategories() -> [LifeCategory] {
        defaultLifeCategorySeeds.map { seed in
            let displayName = seed.parentName.map { "\($0) / \(seed.name)" } ?? seed.name
            let parentColorName = seed.parentName.flatMap { parentName in
                defaultLifeCategorySeeds.first(where: { $0.name == parentName })?.colorName
            }

            return LifeCategory(
                id: UUID(),
                name: displayName,
                symbolName: seed.symbolName,
                colorName: seed.colorName,
                sortOrder: seed.sortOrder,
                parentColorName: parentColorName
            )
        }
    }

    private static func defaultDeadlineCategories() -> [DeadlineCategory] {
        [
            DeadlineCategory(
                id: UUID(),
                name: "School",
                symbolName: "book.closed",
                colorName: "blue",
                sortOrder: 0,
                parentCategoryId: nil
            ),
            DeadlineCategory(
                id: UUID(),
                name: "Admin",
                symbolName: "tray",
                colorName: "gray",
                sortOrder: 1,
                parentCategoryId: nil
            ),
            DeadlineCategory(
                id: UUID(),
                name: "Application",
                symbolName: "doc.text",
                colorName: "purple",
                sortOrder: 2,
                parentCategoryId: nil
            ),
            DeadlineCategory(
                id: UUID(),
                name: "Personal",
                symbolName: "person",
                colorName: "pink",
                sortOrder: 3,
                parentCategoryId: nil
            ),
            DeadlineCategory(
                id: UUID(),
                name: "Errand",
                symbolName: "checkmark.circle",
                colorName: "orange",
                sortOrder: 4,
                parentCategoryId: nil
            ),
            DeadlineCategory(
                id: UUID(),
                name: "Reminder",
                symbolName: "alarm",
                colorName: "yellow",
                sortOrder: 5,
                parentCategoryId: nil
            ),
            DeadlineCategory(
                id: UUID(),
                name: "Other",
                symbolName: "circle",
                colorName: "gray",
                sortOrder: 6,
                parentCategoryId: nil
            ),
        ]
    }
}
