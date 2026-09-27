enum HorizontalWeekDirection: Equatable {
    case earlier
    case later
}

struct CircularWeekWorkingSet<Value> {
    private(set) var values: [Int: Value] = [:]

    mutating func replaceCenter(_ value: Value, at index: Int) {
        values = [index: value]
    }

    func value(for index: Int) -> Value? {
        values[index]
    }

    func request(
        direction: HorizontalWeekDirection,
        around index: Int
    ) -> Int? {
        let requestedIndex = index + (direction == .later ? 1 : -1)
        return values[requestedIndex] == nil ? requestedIndex : nil
    }

    mutating func insert(
        _ value: Value,
        for index: Int,
        around anchor: Int
    ) {
        values[index] = value
        let retainedIndices = Set([anchor - 1, anchor, anchor + 1])
        values = values.filter { retainedIndices.contains($0.key) }
    }
}
