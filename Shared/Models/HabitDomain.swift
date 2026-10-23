import Foundation

enum HabitDotSize: String, CaseIterable, Sendable {
    case small
    case medium
    case large

    /// Unknown stored values fall back to medium.
    init(storedValue: String) {
        self = HabitDotSize(rawValue: storedValue) ?? .medium
    }

    var diameter: CGFloat {
        switch self {
        case .small: 8
        case .medium: 14
        case .large: 20
        }
    }
}

struct HabitSnapshot: Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    var colorHex: String
    var sortOrder: Double
    var isArchived: Bool
    var createdAt: Date
    var updatedAt: Date
}

struct HabitEntrySnapshot: Identifiable, Hashable, Sendable {
    let id: UUID
    let habitID: UUID
    let day: HabitDay
    var isCompleted: Bool
    /// False on older records, including removal tombstones.
    var isIncomplete: Bool
    var dotSize: HabitDotSize
    var note: String
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID,
        habitID: UUID,
        day: HabitDay,
        isCompleted: Bool,
        isIncomplete: Bool = false,
        dotSize: HabitDotSize,
        note: String,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.habitID = habitID
        self.day = day
        self.isCompleted = isCompleted
        self.isIncomplete = isIncomplete
        self.dotSize = dotSize
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Builds a snapshot from stored values; entries with an invalid day key are not shown.
    init?(
        id: UUID,
        habitID: UUID,
        dayKey: String,
        isCompleted: Bool,
        isIncomplete: Bool = false,
        dotSizeRawValue: String,
        note: String,
        createdAt: Date,
        updatedAt: Date
    ) {
        guard let day = HabitDay(key: dayKey) else { return nil }
        self.init(
            id: id,
            habitID: habitID,
            day: day,
            isCompleted: isCompleted,
            isIncomplete: isIncomplete,
            dotSize: HabitDotSize(storedValue: dotSizeRawValue),
            note: note,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    var cellKey: HabitCellKey {
        HabitCellKey(habitID: habitID, day: day)
    }

    var hasNote: Bool {
        !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct HabitCellKey: Hashable, Sendable {
    let habitID: UUID
    let day: HabitDay
}

enum HabitEntryResolutionPolicy {
    /// Newest by updatedAt, then createdAt, then id string; independent of input order.
    /// Cancelled entries take part, so a newer cancel hides an older completed copy.
    static func winner(of entries: [HabitEntrySnapshot]) -> HabitEntrySnapshot? {
        entries.max { isOrderedBefore($0, $1) }
    }

    static func resolve(_ entries: [HabitEntrySnapshot]) -> [HabitCellKey: HabitEntrySnapshot] {
        Dictionary(grouping: entries, by: \.cellKey).compactMapValues(winner(of:))
    }

    /// A local write's version time is always later than every known copy of the cell,
    /// even when this device's clock is behind.
    static func nextUpdatedAt(now: Date, latestKnown: Date?) -> Date {
        guard let latestKnown else { return now }
        return max(now, latestKnown.addingTimeInterval(0.001))
    }

    private static func isOrderedBefore(_ lhs: HabitEntrySnapshot, _ rhs: HabitEntrySnapshot) -> Bool {
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

struct HabitColorSwatch: Hashable, Sendable {
    let name: String
    let hex: String
}

/// Mid-tone colors that stay clear on both light and dark backgrounds.
enum HabitPalette {
    static let swatches: [HabitColorSwatch] = [
        HabitColorSwatch(name: "Coral", hex: "#E5675A"),
        HabitColorSwatch(name: "Orange", hex: "#F0913A"),
        HabitColorSwatch(name: "Mustard", hex: "#D4A72C"),
        HabitColorSwatch(name: "Green", hex: "#4CAF6A"),
        HabitColorSwatch(name: "Teal", hex: "#2FA4A0"),
        HabitColorSwatch(name: "Blue", hex: "#3D8BEB"),
        HabitColorSwatch(name: "Indigo", hex: "#6A6FE0"),
        HabitColorSwatch(name: "Purple", hex: "#A65FD8"),
        HabitColorSwatch(name: "Rose", hex: "#DD6A97"),
        HabitColorSwatch(name: "Taupe", hex: "#9A8572"),
    ]

    /// The first palette color no active habit uses; once all are used, the least used one.
    static func nextColorHex(usedBy activeColorHexes: [String]) -> String {
        let usage = Dictionary(grouping: activeColorHexes.map { $0.uppercased() }, by: { $0 })
            .mapValues(\.count)
        return swatches.min { lhs, rhs in
            usage[lhs.hex, default: 0] < usage[rhs.hex, default: 0]
        }!.hex
    }

    static func name(forHex hex: String) -> String? {
        swatches.first { $0.hex.caseInsensitiveCompare(hex) == .orderedSame }?.name
    }
}
