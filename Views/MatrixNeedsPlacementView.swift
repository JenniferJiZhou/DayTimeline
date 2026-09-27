import SwiftUI

struct MatrixNeedsPlacementView: View {
    @ObservedObject var matrixStore: MatrixStore
    @Environment(\.dismiss) private var dismiss

    let items: [MatrixItemSnapshot]
    let unresolvedDeadlines: [MatrixDeadlineProjection.Unresolved]
    let rows: [MatrixRowSnapshot]
    let periods: [MatrixPeriodSnapshot]
    let onEditMatrix: () -> Void

    var body: some View {
        List {
            if items.isEmpty && unresolvedDeadlines.isEmpty {
                ContentUnavailableView(
                    "Everything is placed",
                    systemImage: "checkmark.circle",
                    description: Text("There are no Matrix items or DDLs needing attention.")
                )
            }

            if !items.isEmpty {
                Section("Matrix Items") {
                    ForEach(items) { item in
                        MatrixItemPlacementRepairRow(
                            matrixStore: matrixStore,
                            item: item,
                            rows: rows,
                            periods: periods,
                            onEditMatrix: onEditMatrix
                        )
                    }
                }
            }

            if !unresolvedDeadlines.isEmpty {
                Section("Hard Deadlines") {
                    ForEach(unresolvedDeadlines) { unresolved in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(unresolved.occurrence.deadline.title)
                                .font(AppTypography.text(.headline))
                            Text(deadlineExplanation(unresolved.reason))
                                .font(AppTypography.text(.callout))
                                .foregroundStyle(.secondary)
                            Button("Open Matrix Edit", action: onEditMatrix)
                                .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .navigationTitle("Needs Placement")
        .frame(minWidth: 520, minHeight: 420)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }

    private func deadlineExplanation(_ reason: MatrixDeadlineProjection.UnresolvedReason) -> String {
        switch reason {
        case .missingRow:
            "This DDL needs a matching category row. Bind its category in Matrix Edit."
        case .ambiguousRow:
            "This DDL matches duplicate category rows. Remove the duplicate in Matrix Edit."
        case .missingPeriod:
            "This DDL is outside every current Period. Extend or add a Period in Matrix Edit."
        case .ambiguousPeriod:
            "This DDL matches overlapping Periods. Remove the overlap in Matrix Edit."
        }
    }
}

private struct MatrixItemPlacementRepairRow: View {
    @ObservedObject var matrixStore: MatrixStore

    let item: MatrixItemSnapshot
    let rows: [MatrixRowSnapshot]
    let periods: [MatrixPeriodSnapshot]
    let onEditMatrix: () -> Void

    @State private var selectedRowID: UUID?
    @State private var selectedPeriodID: UUID?
    @State private var errorMessage: String?

    init(
        matrixStore: MatrixStore,
        item: MatrixItemSnapshot,
        rows: [MatrixRowSnapshot],
        periods: [MatrixPeriodSnapshot],
        onEditMatrix: @escaping () -> Void
    ) {
        self.matrixStore = matrixStore
        self.item = item
        self.rows = rows
        self.periods = periods
        self.onEditMatrix = onEditMatrix

        let compatibleRows = rows
            .filter { $0.lifeCategoryID == item.lifeCategoryID }
            .sorted { $0.sortOrder < $1.sortOrder }
        let sortedPeriods = periods.sorted {
            $0.sortOrder == $1.sortOrder
                ? $0.startDate < $1.startDate
                : $0.sortOrder < $1.sortOrder
        }
        _selectedRowID = State(
            initialValue: compatibleRows.contains(where: { $0.id == item.rowID })
                ? item.rowID
                : compatibleRows.first?.id
        )
        _selectedPeriodID = State(
            initialValue: sortedPeriods.contains(where: { $0.id == item.currentPeriodID })
                ? item.currentPeriodID
                : sortedPeriods.first?.id
        )
    }

    private var compatibleRows: [MatrixRowSnapshot] {
        rows
            .filter { $0.lifeCategoryID == item.lifeCategoryID }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var sortedPeriods: [MatrixPeriodSnapshot] {
        periods.sorted {
            $0.sortOrder == $1.sortOrder
                ? $0.startDate < $1.startDate
                : $0.sortOrder < $1.sortOrder
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(item.title)
                .font(AppTypography.text(.headline))

            if compatibleRows.isEmpty {
                Text("Add or bind a Matrix row for this item's category before placing it.")
                    .font(AppTypography.text(.callout))
                    .foregroundStyle(.secondary)
                Button("Open Matrix Edit", action: onEditMatrix)
                    .buttonStyle(.bordered)
            } else if sortedPeriods.isEmpty {
                Text("Add a Period before placing this item.")
                    .font(AppTypography.text(.callout))
                    .foregroundStyle(.secondary)
                Button("Open Matrix Edit", action: onEditMatrix)
                    .buttonStyle(.bordered)
            } else {
                HStack {
                    Picker("Row", selection: $selectedRowID) {
                        ForEach(compatibleRows) { row in
                            Text(row.name).tag(Optional(row.id))
                        }
                    }
                    Picker("Period", selection: $selectedPeriodID) {
                        ForEach(sortedPeriods) { period in
                            Text(period.title).tag(Optional(period.id))
                        }
                    }
                    Button("Place", action: place)
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedRowID == nil || selectedPeriodID == nil)
                }
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
    }

    private func place() {
        guard let selectedRowID, let selectedPeriodID else { return }
        do {
            try matrixStore.placeItem(
                id: item.id,
                rowID: selectedRowID,
                periodID: selectedPeriodID,
                now: .now
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
