import Foundation

enum MatrixCardKind: Int, Hashable, Sendable {
    case deadline
    case catchUp
    case planned
}

struct MatrixCardDescriptor: Identifiable, Hashable, Sendable {
    var id: UUID
    var kind: MatrixCardKind
    var sortOrder: Double
    var date: Date?
}

struct MatrixCollapsedCards: Hashable, Sendable {
    var visible: [MatrixCardDescriptor]
    var hiddenCount: Int
}

enum MatrixPresentationPolicy {
    static let completedHideDelay: TimeInterval = 10

    static func isNormallyVisible(status: MatrixItemStatus) -> Bool {
        status == .planned || status == .catchUp
    }

    static func visibleItems(_ items: [MatrixItemSnapshot]) -> [MatrixItemSnapshot] {
        items.filter { isNormallyVisible(status: $0.status) }
    }

    static func orderedCards(
        deadlines: [MatrixCardDescriptor],
        catchUp: [MatrixCardDescriptor],
        planned: [MatrixCardDescriptor]
    ) -> [MatrixCardDescriptor] {
        (deadlines + catchUp + planned).sorted(by: cardPrecedes)
    }

    static func collapsedCards(
        deadlines: [MatrixCardDescriptor],
        catchUp: [MatrixCardDescriptor],
        planned: [MatrixCardDescriptor],
        limit: Int = 4
    ) -> MatrixCollapsedCards {
        let ordered = orderedCards(deadlines: deadlines, catchUp: catchUp, planned: planned)
        let visibleCount = min(max(0, limit), ordered.count)
        return MatrixCollapsedCards(
            visible: Array(ordered.prefix(visibleCount)),
            hiddenCount: ordered.count - visibleCount
        )
    }

    private static func cardPrecedes(_ lhs: MatrixCardDescriptor, _ rhs: MatrixCardDescriptor) -> Bool {
        if lhs.kind != rhs.kind {
            return lhs.kind.rawValue < rhs.kind.rawValue
        }
        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }
        if lhs.date != rhs.date {
            return (lhs.date ?? .distantFuture) < (rhs.date ?? .distantFuture)
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

struct MatrixProjectionCacheEntry<Cell: Hashable, Identifier: Hashable, Value: Equatable>: Equatable {
    var id: Identifier
    var cell: Cell
    var value: Value
}

enum MatrixProjectionCacheMutation<Cell: Hashable, Identifier: Hashable, Value: Equatable> {
    case upsert(MatrixProjectionCacheEntry<Cell, Identifier, Value>)
    case remove(Identifier)
}

struct MatrixCellProjectionCache<Cell: Hashable, Identifier: Hashable, Value: Equatable> {
    private var entriesByID: [Identifier: MatrixProjectionCacheEntry<Cell, Identifier, Value>] = [:]
    private var entryIDsByCell: [Cell: Set<Identifier>] = [:]

    private(set) var valuesByCell: [Cell: [Value]] = [:]
    private(set) var totalSortCount = 0
    private(set) var totalMutationCount = 0

    @discardableResult
    mutating func reconcile(
        _ entries: [MatrixProjectionCacheEntry<Cell, Identifier, Value>],
        sortedBy areInIncreasingOrder: (Value, Value) -> Bool
    ) -> Set<Cell> {
        var nextEntriesByID: [Identifier: MatrixProjectionCacheEntry<Cell, Identifier, Value>] = [:]
        for entry in entries {
            nextEntriesByID[entry.id] = entry
        }

        var mutations: [MatrixProjectionCacheMutation<Cell, Identifier, Value>] = []
        let identifiers = Set(entriesByID.keys).union(nextEntriesByID.keys)
        for identifier in identifiers where entriesByID[identifier] != nextEntriesByID[identifier] {
            if let next = nextEntriesByID[identifier] {
                mutations.append(.upsert(next))
            } else {
                mutations.append(.remove(identifier))
            }
        }

        return apply(mutations, sortedBy: areInIncreasingOrder)
    }

    @discardableResult
    mutating func apply(
        _ mutations: [MatrixProjectionCacheMutation<Cell, Identifier, Value>],
        sortedBy areInIncreasingOrder: (Value, Value) -> Bool
    ) -> Set<Cell> {
        var affectedCells = Set<Cell>()
        for mutation in mutations {
            switch mutation {
            case let .upsert(entry):
                guard entriesByID[entry.id] != entry else { continue }
                if let previous = entriesByID[entry.id] {
                    entryIDsByCell[previous.cell]?.remove(entry.id)
                    if entryIDsByCell[previous.cell]?.isEmpty == true {
                        entryIDsByCell.removeValue(forKey: previous.cell)
                    }
                    affectedCells.insert(previous.cell)
                }
                entriesByID[entry.id] = entry
                entryIDsByCell[entry.cell, default: []].insert(entry.id)
                affectedCells.insert(entry.cell)
                totalMutationCount += 1
            case let .remove(identifier):
                guard let previous = entriesByID.removeValue(forKey: identifier) else { continue }
                entryIDsByCell[previous.cell]?.remove(identifier)
                if entryIDsByCell[previous.cell]?.isEmpty == true {
                    entryIDsByCell.removeValue(forKey: previous.cell)
                }
                affectedCells.insert(previous.cell)
                totalMutationCount += 1
            }
        }

        for cell in affectedCells {
            let values = (entryIDsByCell[cell] ?? [])
                .compactMap { entriesByID[$0]?.value }
                .sorted(by: areInIncreasingOrder)
            if values.isEmpty {
                valuesByCell.removeValue(forKey: cell)
            } else {
                valuesByCell[cell] = values
            }
            totalSortCount += 1
        }

        return affectedCells
    }
}

enum MatrixGridInteractionPolicy {
    static func currentPeriodID(
        now: Date,
        periods: [MatrixPeriodSnapshot]
    ) -> UUID? {
        periods.first {
            $0.startDate <= now && now < $0.endDateExclusive
        }?.id
    }

    static func laterPeriods(
        after periodID: UUID,
        periods: [MatrixPeriodSnapshot]
    ) -> [MatrixPeriodSnapshot] {
        guard let current = periods.first(where: { $0.id == periodID }) else {
            return []
        }

        return periods
            .filter { $0.startDate >= current.endDateExclusive }
            .sorted {
                if $0.startDate != $1.startDate {
                    return $0.startDate < $1.startDate
                }
                if $0.endDateExclusive != $1.endDateExclusive {
                    return $0.endDateExclusive < $1.endDateExclusive
                }
                if $0.sortOrder != $1.sortOrder {
                    return $0.sortOrder < $1.sortOrder
                }
                return $0.id.uuidString < $1.id.uuidString
            }
    }

    static func toggling(rowID: UUID, in expandedRowIDs: Set<UUID>) -> Set<UUID> {
        var updated = expandedRowIDs
        if updated.contains(rowID) {
            updated.remove(rowID)
        } else {
            updated.insert(rowID)
        }
        return updated
    }
}
