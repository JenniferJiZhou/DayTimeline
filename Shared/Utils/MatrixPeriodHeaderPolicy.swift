import Foundation

enum MatrixPeriodHeaderPolicy {
    struct Presentation: Equatable {
        var title: String
        var dateRange: String?
    }

    static func presentation(
        for period: MatrixPeriodSnapshot,
        showDateRanges: Bool = false,
        calendar: Calendar = .current
    ) -> Presentation {
        guard showDateRanges,
              period.startDate < period.endDateExclusive,
              let inclusiveEnd = calendar.date(byAdding: .day, value: -1, to: period.endDateExclusive)
        else {
            return Presentation(title: period.title, dateRange: nil)
        }

        let start = calendar.dateComponents([.year, .month, .day], from: period.startDate)
        let end = calendar.dateComponents([.year, .month, .day], from: inclusiveEnd)
        let includesYear = start.year != end.year
        let startLabel = dateLabel(start, includesYear: includesYear)
        let endLabel = dateLabel(end, includesYear: includesYear)
        let range = calendar.isDate(period.startDate, inSameDayAs: inclusiveEnd)
            ? startLabel
            : "\(startLabel)–\(endLabel)"
        return Presentation(title: period.title, dateRange: "(\(range))")
    }

    private static func dateLabel(_ date: DateComponents, includesYear: Bool) -> String {
        let monthAndDay = "\(date.month ?? 1)/\(date.day ?? 1)"
        return includesYear ? "\(monthAndDay)/\(date.year ?? 1)" : monthAndDay
    }
}
