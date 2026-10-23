import SwiftUI

/// A check-in dot centred in a fixed 44×44 cell. The dot size never changes the
/// cell. A note adds a faint ring of petals just outside the dot.
struct HabitDotView: View {
    static let cellSide: CGFloat = 44

    let size: HabitDotSize
    let color: Color
    let hasNote: Bool

    var body: some View {
        ZStack {
            if hasNote {
                HabitNotePetals(diameter: size.diameter, color: color)
            }
            Circle()
                .fill(color)
                .frame(width: size.diameter, height: size.diameter)
        }
        .frame(width: Self.cellSide, height: Self.cellSide)
        .accessibilityHidden(true)
    }
}

/// Small low-opacity ellipses around the dot, reaching at most about 3 pt
/// beyond its edge and scaling with its size.
struct HabitNotePetals: View {
    static let petalCount = 8
    static let maximumReach: CGFloat = 3

    let diameter: CGFloat
    let color: Color

    var body: some View {
        let reach = Self.reach(for: diameter)
        let radius = diameter / 2
        let length = reach + radius * 0.5
        let thickness = max(3, diameter * 0.42)
        ZStack {
            ForEach(0..<Self.petalCount, id: \.self) { index in
                Ellipse()
                    .fill(color.opacity(0.42))
                    .frame(width: thickness, height: length)
                    .offset(y: -(radius + reach - length / 2))
                    .rotationEffect(.degrees(Double(index) * 360 / Double(Self.petalCount)))
            }
        }
        .frame(width: diameter + reach * 2, height: diameter + reach * 2)
    }

    /// 1.8 pt for the small dot, 3 pt for the large one.
    static func reach(for diameter: CGFloat) -> CGFloat {
        let smallest = HabitDotSize.small.diameter
        let largest = HabitDotSize.large.diameter
        let progress = min(max((diameter - smallest) / (largest - smallest), 0), 1)
        return maximumReach * (0.6 + 0.4 * progress)
    }
}

/// Two dark-gray rings distinguish an explicit incomplete day from a blank cell.
struct HabitIncompleteMark: View {
    let hasNote: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var color: Color { Color(white: colorScheme == .dark ? 0.48 : 0.32) }

    var body: some View {
        ZStack {
            if hasNote {
                HabitNotePetals(diameter: 14, color: color)
            }
            Circle().stroke(color, lineWidth: 1.5).frame(width: 14, height: 14)
            Circle().stroke(color, lineWidth: 1.5).frame(width: 6, height: 6)
        }
        .frame(width: HabitDotView.cellSide, height: HabitDotView.cellSide)
        .accessibilityHidden(true)
    }
}

enum HabitCellAccessibility {
    static func label(habitTitle: String, day: HabitDay) -> String {
        "\(habitTitle), \(HabitDatePolicy.fullTitle(day))"
    }

    static func value(for entry: HabitEntrySnapshot?, isFuture: Bool) -> String {
        guard let entry else {
            return isFuture ? "Future day, not available" : "Not checked in"
        }
        if !entry.isCompleted {
            guard entry.isIncomplete else { return "Not checked in" }
            return entry.hasNote ? "Not completed, with note" : "Not completed"
        }
        let size = sizeName(entry.dotSize)
        return entry.hasNote ? "Checked in, \(size), with note" : "Checked in, \(size)"
    }

    static func sizeName(_ size: HabitDotSize) -> String {
        switch size {
        case .small: "small"
        case .medium: "medium"
        case .large: "large"
        }
    }
}

extension Color {
    /// A habit's color, or the accent color when the stored value is not a hex color.
    init(habitHex: String) {
        self = Color(hexRGB: habitHex) ?? .accentColor
    }
}

#Preview("Habit dots") {
    let color = Color(habitHex: HabitPalette.swatches[5].hex)
    VStack(spacing: 0) {
        ForEach([false, true], id: \.self) { hasNote in
            HStack(spacing: 0) {
                ForEach(HabitDotSize.allCases, id: \.self) { size in
                    HabitDotView(size: size, color: color, hasNote: hasNote)
                        .border(.quaternary, width: 0.5)
                }
            }
        }
        HStack(spacing: 0) {
            HabitIncompleteMark(hasNote: false)
            HabitIncompleteMark(hasNote: true)
        }
    }
    .padding()
}
