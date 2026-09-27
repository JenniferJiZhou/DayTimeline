import SwiftUI

struct PersonalTaskProgressEntryView: View {
    var entry: PersistedPersonalTaskProgressEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(formattedDate(entry.createdAt))
                .font(AppTypography.text(.caption, weight: .medium))
                .foregroundStyle(.secondary)

            Text(entry.text)
                .font(AppTypography.text(.subheadline))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    private func formattedDate(_ date: Date) -> String {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        let dateYear = calendar.component(.year, from: date)

        if currentYear == dateYear {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }

        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}
