import Foundation

@main
enum CircularWeekWorkingSetTests {
    static func main() {
        var set = CircularWeekWorkingSet<String>()
        assert(set.values.isEmpty)

        set.replaceCenter("week-10", at: 10)
        assert(set.values == [10: "week-10"])
        assert(set.value(for: 10) == "week-10")
        assert(set.value(for: 9) == nil)

        assert(set.request(direction: .later, around: 10) == 11)
        set.insert("week-11", for: 11, around: 10)
        assert(set.request(direction: .later, around: 10) == nil)
        assert(set.request(direction: .earlier, around: 10) == 9)
        set.insert("week-9", for: 9, around: 10)
        assert(Set(set.values.keys) == Set([9, 10, 11]))

        set.insert("week-12", for: 12, around: 11)
        assert(Set(set.values.keys) == Set([10, 11, 12]))
        assert(set.values[9] == nil)

        set.replaceCenter("week--10", at: -10)
        assert(Set(set.values.keys) == Set([-10]))
        assert(set.request(direction: .later, around: -10) == -9)
        set.insert("week--9", for: -9, around: -10)
        assert(set.request(direction: .later, around: -10) == nil)
        assert(set.request(direction: .earlier, around: -10) == -11)
        set.insert("week--11", for: -11, around: -10)
        assert(Set(set.values.keys) == Set([-11, -10, -9]))

        set.insert("week--12", for: -12, around: -11)
        assert(Set(set.values.keys) == Set([-12, -11, -10]))
        assert(set.values[-9] == nil)

        set.replaceCenter("week-0", at: 0)
        for anchor in 0..<100 {
            let nextIndex = anchor + 1
            assert(set.request(direction: .later, around: anchor) == nextIndex)
            set.insert("week-\(nextIndex)", for: nextIndex, around: anchor)
            assert(set.values.count <= 3)
        }

        var loadedEarlierWeek = false
        for anchor in stride(from: 100, through: 1, by: -1) {
            let previousIndex = anchor - 1
            if let requestedIndex = set.request(direction: .earlier, around: anchor) {
                assert(requestedIndex == previousIndex)
                set.insert("week-\(previousIndex)", for: previousIndex, around: anchor)
                loadedEarlierWeek = true
            }
            assert(set.values.count <= 3)
        }
        assert(loadedEarlierWeek)
    }
}
