import Foundation

@main
enum CalendarViewModePresentationTests {
    static func main() {
        assert(CalendarViewMode.day.showsStandaloneModePicker == false)
        assert(CalendarViewMode.week.showsStandaloneModePicker == false)
        assert(CalendarViewMode.month.showsStandaloneModePicker == true)
        assert(CalendarViewMode.year.showsStandaloneModePicker == true)
        assert(CalendarViewMode.custom.showsStandaloneModePicker == true)
    }
}
