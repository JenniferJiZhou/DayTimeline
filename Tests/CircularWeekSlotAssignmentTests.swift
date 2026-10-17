// Pages that stay on screen must keep their hosts when the window moves, in
// either direction, so only the new week is rendered again.

@main
enum CircularWeekSlotAssignmentTests {
    static func main() {
        // Moving to a later week: weeks 0 and 1 keep slots 1 and 2.
        precondition(CircularWeekSlotAssignment.sourceSlots(previous: [-1, 0, 1], next: [0, 1, 2]) == [1, 2, 0])
        // Moving to an earlier week: weeks 0 and 1 keep slots 0 and 1; only
        // week -1 takes the freed slot. This used to reuse every slot wrongly.
        precondition(CircularWeekSlotAssignment.sourceSlots(previous: [0, 1, 2], next: [-1, 0, 1]) == [2, 0, 1])
        // Unchanged window keeps every slot.
        precondition(CircularWeekSlotAssignment.sourceSlots(previous: [4, 5, 6], next: [4, 5, 6]) == [0, 1, 2])
        // A jump far away reuses the slots in order.
        precondition(CircularWeekSlotAssignment.sourceSlots(previous: [0, 1, 2], next: [9, 10, 11]) == [0, 1, 2])
        // First fill and fewer pages than slots still return every slot once.
        precondition(CircularWeekSlotAssignment.sourceSlots(previous: [], next: [0, 1, 2]) == [0, 1, 2])
        precondition(CircularWeekSlotAssignment.sourceSlots(previous: [0, 1, 2], next: [1]) == [1, 0, 2])
        for previous in [[0, 1, 2], [-1, 0, 1], []] {
            for next in [[-2, -1, 0], [1, 2, 3], [0, 1, 2]] {
                let slots = CircularWeekSlotAssignment.sourceSlots(previous: previous, next: next)
                precondition(Set(slots) == Set(0..<3) && slots.count == 3)
                for (index, page) in next.enumerated() {
                    if let old = previous.firstIndex(of: page) { precondition(slots[index] == old) }
                }
            }
        }
        print("CircularWeekSlotAssignment tests passed")
    }
}
