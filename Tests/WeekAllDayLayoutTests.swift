import Foundation

@main enum WeekAllDayLayoutTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 16))!
        let category = LifeCategory(id: UUID(), name: "Holiday", symbolName: "house", colorName: "yellow", sortOrder: 0)
        let categoryFixture = category
        func date(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: start)! }
        func occurrence(_ offset: Int, title: String = "Reading Week", category: LifeCategory? = nil, endOffset: Int? = nil) -> ScheduledEventOccurrence {
            let event = ScheduledEvent(id: UUID(), title: title, category: category ?? categoryFixture,
                startTime: date(offset), endTime: date(endOffset ?? offset + 1), isAllDay: true)
            return ScheduledEventOccurrence(event: event, occurrenceStartTime: event.startTime, occurrenceEndTime: event.endTime)
        }
        let first = occurrence(0), second = occurrence(1), third = occurrence(2)
        func columns(_ events: [[ScheduledEventOccurrence]], memos: [Int]? = nil) -> [WeekAllDayColumn] {
            events.enumerated().map { index, events in
                WeekAllDayColumn(date: date(index), memoRowCount: memos?[index] ?? 0, occurrences: events)
            }
        }
        let connected = WeekAllDayLayout.make(columns: columns([[first], [second], [third], []]), calendar: calendar)
        assert(connected.spans.count == 1, "Consecutive same-title/category records must render as one band")
        let span = connected.spans[0]
        assert(span.startColumn == 0 && span.endColumnExclusive == 3 && span.row == 0)
        assert(connected.rowCounts == [1, 1, 1, 0], "An unrelated empty day must not reserve a header row")
        assert(span.frame(columnWidth: 100, rowHeight: 22, rowSpacing: 2, topInset: 42, horizontalInset: 5)
            == CGRect(x: 5, y: 42, width: 290, height: 22))
        assert(span.occurrence(atX: 0, columnWidth: 100)?.event.id == first.event.id)
        assert(span.occurrence(atX: 100, columnWidth: 100)?.event.id == second.event.id)
        assert(span.occurrence(atX: 299, columnWidth: 100)?.event.id == third.event.id)
        assert(span.occurrence(atX: 300, columnWidth: 100) == nil)

        let gap = WeekAllDayLayout.make(columns: columns([[first], [], [third]]), calendar: calendar)
        assert(gap.spans.count == 2, "A missing day must break the band")
        var otherCategory = category
        otherCategory.id = UUID()
        let different = WeekAllDayLayout.make(columns: columns([[first], [occurrence(1, category: otherCategory)],
            [occurrence(2, title: "Exam")]]), calendar: calendar)
        assert(different.spans.count == 3, "Same title in another category and different titles must stay separate")
        let withMemos = WeekAllDayLayout.make(columns: columns([[first], [second], [third], []], memos: [0, 2, 1, 3]), calendar: calendar)
        assert(withMemos.spans[0].row == 2, "A connected band must clear the tallest memo stack it crosses")
        assert(withMemos.rowCounts == [3, 3, 3, 3])
        let overlaps = WeekAllDayLayout.make(columns: columns([[first, occurrence(0, title: "Holiday")], [second], [third]]), calendar: calendar)
        assert(overlaps.spans.count == 2 && Set(overlaps.spans.map(\.row)).count == 2,
            "Overlapping all-day bands must occupy different lanes")
        let duplicates = WeekAllDayLayout.make(columns: columns([[first, occurrence(0)], [second, occurrence(1)]]), calendar: calendar)
        assert(duplicates.spans.count == 2 && duplicates.spans.allSatisfy { $0.endColumnExclusive == 2 },
            "Two real same-day records must not disappear into one band")
        let multiDay = occurrence(0, endOffset: 9)
        let weekA = WeekAllDayLayout.make(columns: columns(Array(repeating: [multiDay], count: 7)), calendar: calendar)
        let weekBColumns = (7..<10).map { WeekAllDayColumn(date: date($0), memoRowCount: 0,
            occurrences: $0 < 9 ? [multiDay] : []) }
        let weekB = WeekAllDayLayout.make(columns: weekBColumns, calendar: calendar)
        assert(weekA.spans.count == 1 && weekA.spans[0].endColumnExclusive == 7)
        assert(weekB.spans.count == 1 && weekB.spans[0].endColumnExclusive == 2)
        assert(weekB.spans[0].occurrence(atX: 150, columnWidth: 100)?.id == multiDay.id,
            "Clipped week segments must retain the original occurrence identity")
        let discontinuousDates = WeekAllDayLayout.make(columns: [
            WeekAllDayColumn(date: date(0), memoRowCount: 0, occurrences: [first]),
            WeekAllDayColumn(date: date(2), memoRowCount: 0, occurrences: [third])], calendar: calendar)
        assert(discontinuousDates.spans.count == 2, "Adjacent columns with nonconsecutive dates must not connect")
        assert(WeekAllDayLayout.make(columns: [], calendar: calendar).spans.isEmpty)
        print("PASS: contiguous all-day bands, gaps/categories, memo lanes, duplicates, week clipping and per-day selection")
    }
}
