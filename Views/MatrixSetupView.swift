import SwiftUI

enum MatrixSetupMode: Equatable {
    case firstRun
    case edit
}

struct MatrixSetupCategory: Identifiable, Hashable {
    let id: UUID
    let name: String
    let symbolName: String
    let colorName: String
    let parentID: UUID?
    let displayName: String
    let isArchived: Bool
    let isGroup: Bool
    let sortOrder: Int
}

struct MatrixSetupView: View {
    let mode: MatrixSetupMode
    let categories: [MatrixSetupCategory]
    let onPreview: (MatrixConfigurationDraft) throws -> MatrixEditImpact
    let onSave: (MatrixConfigurationDraft) throws -> Void
    let onCancel: () -> Void
    let onDelete: (() throws -> Void)?
    let itemCount: Int
    let focusedRowID: UUID?
    let focusedPeriodID: UUID?

    @State private var workingDraft: MatrixConfigurationDraft
    @State private var fixedDayCount = 7
    @State private var previewImpact: MatrixEditImpact?
    @State private var errorMessage: String?
    @State private var isImpactConfirmationPresented = false
    @State private var isDeleteConfirmationPresented = false
    @State private var editingRowNameID: UUID?
    @FocusState private var focusedField: FocusField?

    private enum FocusField: Hashable {
        case row(UUID)
        case period(UUID)
    }

    init(
        mode: MatrixSetupMode,
        draft: MatrixConfigurationDraft,
        categories: [MatrixSetupCategory],
        onPreview: @escaping (MatrixConfigurationDraft) throws -> MatrixEditImpact,
        onSave: @escaping (MatrixConfigurationDraft) throws -> Void,
        onCancel: @escaping () -> Void,
        onDelete: (() throws -> Void)? = nil,
        itemCount: Int = 0,
        focusedRowID: UUID? = nil,
        focusedPeriodID: UUID? = nil
    ) {
        self.mode = mode
        self.categories = categories
        self.onPreview = onPreview
        self.onSave = onSave
        self.onCancel = onCancel
        self.onDelete = onDelete
        self.itemCount = itemCount
        self.focusedRowID = focusedRowID
        self.focusedPeriodID = focusedPeriodID
        var repairedDraft = draft
        repairedDraft.rows = MatrixRowEditingPolicy.repairDuplicateIDs(in: draft.rows)
        _workingDraft = State(initialValue: repairedDraft)
        if case let .fixedDays(days) = draft.periodGenerationMode {
            _fixedDayCount = State(initialValue: max(days, 1))
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    List {
                    Section("Matrix") {
                        TextField("Matrix Name", text: $workingDraft.name)
                    }

                Section("Range") {
                    DatePicker("Start Date", selection: $workingDraft.startDate, displayedComponents: .date)
                    DatePicker("End Date", selection: inclusiveEndDate, in: workingDraft.startDate..., displayedComponents: .date)
                    Text("End Date is inclusive. Matrix periods are stored with an exclusive end date.")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)
                }

                Section("Time Periods") {
                    Text("These columns divide the Matrix by week or by another time interval you choose.")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)

                    Toggle("Show date ranges", isOn: $workingDraft.showPeriodDateRanges)

                    Picker("Period mode", selection: $workingDraft.periodGenerationMode) {
                        Text("Weekly").tag(MatrixPeriodGenerationMode.weekly)
                        Text("Every N Days").tag(MatrixPeriodGenerationMode.fixedDays(fixedDayCount))
                        Text("Custom").tag(MatrixPeriodGenerationMode.custom)
                    }
                    .onChange(of: workingDraft.periodGenerationMode) { _, newMode in
                        if case .fixedDays = newMode {
                            workingDraft.periodGenerationMode = .fixedDays(fixedDayCount)
                        }
                        if newMode == .custom, workingDraft.periods.isEmpty {
                            addCustomPeriod()
                        } else if newMode != .custom {
                            synchronizeGeneratedPeriods()
                        }
                    }

                    if case .fixedDays = workingDraft.periodGenerationMode {
                        Stepper("Every \(fixedDayCount) Days", value: $fixedDayCount, in: 1...90)
                            .onChange(of: fixedDayCount) { _, newValue in
                                workingDraft.periodGenerationMode = .fixedDays(newValue)
                                synchronizeGeneratedPeriods()
                            }
                    }

                    if workingDraft.periodGenerationMode == .custom {
                        customPeriods
                    } else {
                        generatedPeriodPreview
                    }
                }

                Section("Category Rows") {
                    Text("Each row becomes one horizontal category in the Matrix.")
                        .font(AppTypography.text(.caption))
                        .foregroundStyle(.secondary)

                    ForEach($workingDraft.rows) { $row in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                if editingRowNameID == row.id {
                                    TextField("Row name", text: $row.name)
                                        .focused($focusedField, equals: .row(row.id))
                                        .onSubmit {
                                            finishRowNameEditing(id: row.id)
                                        }
                                } else {
                                    Button {
                                        beginRowNameEditing(id: row.id)
                                    } label: {
                                        Text(row.name.isEmpty ? "Untitled Row" : row.name)
                                            .foregroundStyle(row.name.isEmpty ? .secondary : .primary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Edit Row Name")
                                }

                                Button(role: .destructive) {
                                    deleteRow(id: row.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Delete Row")
                            }
                            LifeCategoryPickerControl(
                                selectedCategory: lifeCategoryBinding(for: $row),
                                fallbackCategories: lifeCategoryOptions,
                                selectableCategoryIDs: Set(selectableCategories.map(\.id))
                            )
                            reorderControls(
                                upLabel: "Move Row Up",
                                downLabel: "Move Row Down",
                                canMoveUp: rowIndex(id: row.id) > 0,
                                canMoveDown: rowIndex(id: row.id) < workingDraft.rows.count - 1,
                                moveUp: { moveRow(id: row.id, by: -1) },
                                moveDown: { moveRow(id: row.id, by: 1) }
                            )
                        }
                    }
                    .onDelete(perform: deleteRows)
                    .onMove(perform: moveRows)

                    Button(action: addRow) {
                        Label("Add Category Row", systemImage: "plus")
                    }
                    .disabled(selectableCategories.isEmpty)
                }

                if let validationMessage = validationMessage ?? errorMessage {
                    Section {
                        Label(validationMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }

                if let previewImpact, mode == .edit {
                    Section("Preview") {
                        Text(impactMessage(previewImpact))
                    }
                }

                    if mode == .edit, onDelete != nil {
                        Section {
                            Button("Delete Matrix", role: .destructive) {
                                isDeleteConfirmationPresented = true
                            }
                        }
                    }
                    }
                    .listStyle(.inset)
                    .padding(.horizontal, MatrixSetupLayoutPolicy.horizontalPadding)
                    .frame(height: MatrixSetupLayoutPolicy.formHeight(availableHeight: geometry.size.height))

                    bottomActionBar
                        .frame(height: MatrixSetupLayoutPolicy.actionBarHeight)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .navigationTitle(mode == .firstRun ? "Set up your Matrix" : "Edit Matrix")
            .onAppear {
                synchronizeGeneratedPeriods()
                if let focusedRowID {
                    beginRowNameEditing(id: focusedRowID)
                } else if let focusedPeriodID {
                    focusedField = .period(focusedPeriodID)
                }
            }
            .onChange(of: focusedField) { _, newValue in
                guard let editingRowNameID,
                      newValue != .row(editingRowNameID)
                else {
                    return
                }
                self.editingRowNameID = nil
            }
            .onChange(of: workingDraft) { _, _ in
                clearPreviewImpact()
            }
            .onChange(of: workingDraft.startDate) { _, _ in
                synchronizeGeneratedPeriods()
            }
            .onChange(of: workingDraft.endDateExclusive) { _, _ in
                synchronizeGeneratedPeriods()
            }
            .confirmationDialog(
                "Apply Matrix changes?",
                isPresented: $isImpactConfirmationPresented,
                titleVisibility: .visible
            ) {
                Button("Apply Changes") {
                    performSave()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(impactMessage(previewImpact ?? MatrixEditImpact()))
            }
            .confirmationDialog(
                "Delete Matrix?",
                isPresented: $isDeleteConfirmationPresented,
                titleVisibility: .visible
            ) {
                Button("Delete Matrix", role: .destructive) {
                    deleteMatrix()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes this Matrix and its \(itemCount) Matrix Items. DDL and Life Categories will remain.")
            }
        }
    }

    private var inclusiveEndDate: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(byAdding: .day, value: -1, to: workingDraft.endDateExclusive)
                    ?? workingDraft.startDate
            },
            set: { inclusiveEnd in
                workingDraft.endDateExclusive = Calendar.current.date(
                    byAdding: .day,
                    value: 1,
                    to: inclusiveEnd
                ) ?? inclusiveEnd
            }
        )
    }

    private var selectableCategories: [MatrixSetupCategory] {
        categories
            .filter { category in
                guard !category.isArchived else {
                    return false
                }
                guard let parentID = category.parentID else {
                    return true
                }
                guard let parent = categories.first(where: { $0.id == parentID }) else {
                    return false
                }
                return parent.isGroup && !parent.isArchived
            }
            .sorted {
                $0.sortOrder == $1.sortOrder
                    ? $0.displayName < $1.displayName
                    : $0.sortOrder < $1.sortOrder
            }
    }

    private var lifeCategoryOptions: [LifeCategory] {
        selectableCategories.map { category in
            LifeCategory(
                id: category.id,
                name: category.displayName,
                symbolName: category.symbolName,
                colorName: category.colorName,
                sortOrder: category.sortOrder
            )
        }
    }

    private func lifeCategoryBinding(
        for row: Binding<MatrixRowSnapshot>
    ) -> Binding<LifeCategory?> {
        Binding(
            get: {
                guard let category = selectableCategories.first(where: {
                    $0.id == row.wrappedValue.lifeCategoryID
                })
                else {
                    return nil
                }
                return LifeCategory(
                    id: category.id,
                    name: category.displayName,
                    symbolName: category.symbolName,
                    colorName: category.colorName,
                    sortOrder: category.sortOrder
                )
            },
            set: { category in
                guard let category,
                      let replacement = selectableCategories.first(where: { $0.id == category.id })
                else {
                    return
                }
                let allDefaultNames = Set(
                    selectableCategories.flatMap { [$0.name, $0.displayName] }
                )
                var updatedRow = row.wrappedValue
                MatrixRowEditingPolicy.applyCategory(
                    id: replacement.id,
                    defaultName: replacement.name,
                    allDefaultNames: allDefaultNames,
                    to: &updatedRow
                )
                row.wrappedValue = updatedRow
            }
        )
    }

    private var defaultCategoryForNewRow: MatrixSetupCategory? {
        if let previousCategoryID = workingDraft.rows.last?.lifeCategoryID,
           let previousCategory = selectableCategories.first(where: { $0.id == previousCategoryID }) {
            return previousCategory
        }
        return selectableCategories.first
    }

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            if let message = errorMessage ?? validationMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            } else {
                Label("Ready to save", systemImage: "checkmark.circle")
                    .font(AppTypography.text(.caption))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            if mode == .edit {
                Button("Preview", action: preview)
                    .buttonStyle(.bordered)
                    .disabled(validationMessage != nil)
            }

            Button("Cancel", action: onCancel)
                .buttonStyle(.bordered)

            Button("Save", action: save)
                .buttonStyle(.borderedProminent)
                .disabled(validationMessage != nil)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    @ViewBuilder
    private var generatedPeriodPreview: some View {
        if !workingDraft.periods.isEmpty {
            ForEach(workingDraft.periods.sorted(by: generatedPeriodComesBefore)) { period in
                HStack {
                    TextField(
                        "Period title",
                        text: generatedPeriodTitleBinding(for: period.id)
                    )
                    .focused($focusedField, equals: .period(period.id))
                    Spacer()
                    Text(periodRange(period))
                        .foregroundStyle(.secondary)
                }
                .font(AppTypography.text(.caption))
            }
        }
    }

    private func generatedPeriodTitleBinding(for periodID: UUID) -> Binding<String> {
        Binding(
            get: {
                workingDraft.periods.first(where: { $0.id == periodID })?.title ?? ""
            },
            set: { title in
                guard let index = workingDraft.periods.firstIndex(where: { $0.id == periodID }) else {
                    return
                }
                workingDraft.periods[index].title = title
            }
        )
    }

    private func synchronizeGeneratedPeriods() {
        guard workingDraft.periodGenerationMode != .custom,
              let generated = try? MatrixPeriodPolicy.generate(
                  start: workingDraft.startDate,
                  endExclusive: workingDraft.endDateExclusive,
                  mode: workingDraft.periodGenerationMode,
                  calendar: .current
              )
        else { return }

        let stabilized = MatrixPeriodPolicy.stabilizedGeneratedPeriods(
            generated,
            using: workingDraft.periods
        )
        if workingDraft.periods != stabilized {
            workingDraft.periods = stabilized
        }
    }

    private func generatedPeriodComesBefore(
        _ lhs: MatrixPeriodSnapshot,
        _ rhs: MatrixPeriodSnapshot
    ) -> Bool {
        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }
        if lhs.startDate != rhs.startDate {
            return lhs.startDate < rhs.startDate
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    @ViewBuilder
    private var customPeriods: some View {
        ForEach($workingDraft.periods) { $period in
            VStack(alignment: .leading, spacing: 8) {
                TextField("Period title", text: $period.title)
                    .focused($focusedField, equals: .period(period.id))
                DatePicker("Start", selection: $period.startDate, displayedComponents: .date)
                DatePicker("End", selection: customInclusiveEnd(for: $period), displayedComponents: .date)
                reorderControls(
                    upLabel: "Move Period Up",
                    downLabel: "Move Period Down",
                    canMoveUp: periodIndex(id: period.id) > 0,
                    canMoveDown: periodIndex(id: period.id) < workingDraft.periods.count - 1,
                    moveUp: { movePeriod(id: period.id, by: -1) },
                    moveDown: { movePeriod(id: period.id, by: 1) }
                )
            }
        }
        .onDelete(perform: deletePeriods)
        .onMove(perform: movePeriods)

        Button("Add Period", action: addCustomPeriod)
    }

    private func customInclusiveEnd(for period: Binding<MatrixPeriodSnapshot>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(byAdding: .day, value: -1, to: period.wrappedValue.endDateExclusive)
                    ?? period.wrappedValue.startDate
            },
            set: { inclusiveEnd in
                period.wrappedValue.endDateExclusive = Calendar.current.date(
                    byAdding: .day,
                    value: 1,
                    to: inclusiveEnd
                ) ?? inclusiveEnd
            }
        )
    }

    private var validationMessage: String? {
        if workingDraft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "A Matrix name is required."
        }
        if workingDraft.endDateExclusive <= workingDraft.startDate {
            return "End Date must be on or after Start Date."
        }
        if workingDraft.rows.isEmpty {
            return "Add at least one category row."
        }
        if workingDraft.rows.contains(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return "Each row needs a name."
        }
        let selectableCategoryIDs = Set(selectableCategories.map(\.id))
        if workingDraft.rows.contains(where: { !selectableCategoryIDs.contains($0.lifeCategoryID) }) {
            return "Each row needs an active, selectable Life Category."
        }
        do {
            switch workingDraft.periodGenerationMode {
            case .weekly, .fixedDays:
                let generated = try MatrixPeriodPolicy.generate(
                    start: workingDraft.startDate,
                    endExclusive: workingDraft.endDateExclusive,
                    mode: workingDraft.periodGenerationMode,
                    calendar: .current
                )
                let stabilized = MatrixPeriodPolicy.stabilizedGeneratedPeriods(
                    generated,
                    using: workingDraft.periods
                )
                guard stabilized.allSatisfy({
                    !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }) else {
                    return "Each generated Period needs a title."
                }
            case .custom:
                try MatrixPeriodPolicy.validate(workingDraft.periods)
                guard !workingDraft.periods.isEmpty else {
                    return "Add at least one custom period."
                }
                guard workingDraft.periods.allSatisfy({
                    $0.startDate >= workingDraft.startDate && $0.endDateExclusive <= workingDraft.endDateExclusive
                }) else {
                    return "Custom periods must stay within the Matrix range."
                }
                guard workingDraft.periods.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                    return "Each custom period needs a title."
                }
            }
        } catch MatrixConfigurationError.overlappingPeriods {
            return "Custom periods cannot overlap."
        } catch {
            return "Check the Matrix period dates."
        }
        return nil
    }

    private func periodRange(_ period: MatrixPeriodSnapshot) -> String {
        "\(period.startDate.formatted(date: .abbreviated, time: .omitted)) – \(inclusiveDate(for: period.endDateExclusive).formatted(date: .abbreviated, time: .omitted))"
    }

    private func inclusiveDate(for exclusiveEnd: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: -1, to: exclusiveEnd) ?? exclusiveEnd
    }

    private func addRow() {
        guard let category = defaultCategoryForNewRow else { return }
        workingDraft.rows.append(
            MatrixRowSnapshot(
                id: UUID(),
                matrixID: workingDraft.matrixID,
                name: category.name,
                lifeCategoryID: category.id,
                sortOrder: workingDraft.rows.count
            )
        )
    }

    private func deleteRows(at offsets: IndexSet) {
        workingDraft.rows.remove(atOffsets: offsets)
        normalizeRowSortOrders()
    }

    private func deleteRow(id: UUID) {
        guard let index = workingDraft.rows.firstIndex(where: { $0.id == id }) else {
            return
        }
        workingDraft.rows.remove(at: index)
        if editingRowNameID == id {
            editingRowNameID = nil
            focusedField = nil
        }
        normalizeRowSortOrders()
    }

    private func beginRowNameEditing(id: UUID) {
        editingRowNameID = id
        Task { @MainActor in
            focusedField = .row(id)
        }
    }

    private func finishRowNameEditing(id: UUID) {
        guard editingRowNameID == id else {
            return
        }
        editingRowNameID = nil
        if focusedField == .row(id) {
            focusedField = nil
        }
    }

    private func moveRows(from source: IndexSet, to destination: Int) {
        workingDraft.rows.move(fromOffsets: source, toOffset: destination)
        normalizeRowSortOrders()
    }

    private func rowIndex(id: UUID) -> Int {
        workingDraft.rows.firstIndex(where: { $0.id == id }) ?? 0
    }

    private func moveRow(id: UUID, by distance: Int) {
        let source = rowIndex(id: id)
        let destination = source + distance
        guard workingDraft.rows.indices.contains(destination) else { return }
        workingDraft.rows.swapAt(source, destination)
        normalizeRowSortOrders()
    }

    private func normalizeRowSortOrders() {
        for index in workingDraft.rows.indices {
            workingDraft.rows[index].sortOrder = index
        }
    }

    private func addCustomPeriod() {
        let calendar = Calendar.current
        let start = workingDraft.periods.map(\.endDateExclusive).max() ?? workingDraft.startDate
        let end = min(
            calendar.date(byAdding: .day, value: 1, to: start) ?? workingDraft.endDateExclusive,
            workingDraft.endDateExclusive
        )
        workingDraft.periods.append(
            MatrixPeriodSnapshot(
                id: UUID(),
                title: "Period \(workingDraft.periods.count + 1)",
                startDate: start,
                endDateExclusive: end,
                sortOrder: workingDraft.periods.count
            )
        )
    }

    private func deletePeriods(at offsets: IndexSet) {
        workingDraft.periods.remove(atOffsets: offsets)
        normalizePeriodSortOrders()
    }

    private func movePeriods(from source: IndexSet, to destination: Int) {
        workingDraft.periods.move(fromOffsets: source, toOffset: destination)
        normalizePeriodSortOrders()
    }

    private func periodIndex(id: UUID) -> Int {
        workingDraft.periods.firstIndex(where: { $0.id == id }) ?? 0
    }

    private func movePeriod(id: UUID, by distance: Int) {
        let source = periodIndex(id: id)
        let destination = source + distance
        guard workingDraft.periods.indices.contains(destination) else { return }
        workingDraft.periods.swapAt(source, destination)
        normalizePeriodSortOrders()
    }

    private func normalizePeriodSortOrders() {
        for index in workingDraft.periods.indices {
            workingDraft.periods[index].sortOrder = index
        }
    }

    private func preview() {
        guard validationMessage == nil else { return }
        do {
            previewImpact = try onPreview(workingDraft)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func clearPreviewImpact() {
        previewImpact = nil
    }

    private func reorderControls(
        upLabel: String,
        downLabel: String,
        canMoveUp: Bool,
        canMoveDown: Bool,
        moveUp: @escaping () -> Void,
        moveDown: @escaping () -> Void
    ) -> some View {
        HStack {
            Button(upLabel, action: moveUp)
                .buttonStyle(.borderless)
                .disabled(!canMoveUp)
            Button(downLabel, action: moveDown)
                .buttonStyle(.borderless)
                .disabled(!canMoveDown)
        }
        .font(AppTypography.text(.caption))
    }

    private func save() {
        guard validationMessage == nil else { return }
        if mode == .edit {
            do {
                let impact = try onPreview(workingDraft)
                previewImpact = impact
                if impact.movedItemCount > 0 || impact.needsPlacementItemCount > 0 {
                    isImpactConfirmationPresented = true
                } else {
                    performSave()
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            performSave()
        }
    }

    private func performSave() {
        do {
            try onSave(workingDraft)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteMatrix() {
        do {
            try onDelete?()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func impactMessage(_ impact: MatrixEditImpact) -> String {
        "This change moves \(impact.movedItemCount) items and leaves \(impact.needsPlacementItemCount) items needing placement. DDL dates will not be changed."
    }
}
