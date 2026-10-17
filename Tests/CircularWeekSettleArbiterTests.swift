import CoreGraphics

// A snap's completion must not act once a newer swipe has taken over, and the
// swipe that took over learns where the interrupted snap was heading.

@main
enum CircularWeekSettleArbiterTests {
    static func main() {
        var arbiter = CircularWeekSettleArbiter()
        arbiter.interrupt() // interrupting while idle is a no-op
        precondition(!arbiter.isSettling)
        precondition(arbiter.takeInterruptedTarget() == nil)

        // A snap that finishes undisturbed runs its completion once.
        let first = arbiter.begin(target: 1)
        precondition(arbiter.isSettling)
        precondition(arbiter.finish(first))
        precondition(!arbiter.finish(first), "a completion runs only once")
        precondition(!arbiter.isSettling)
        precondition(arbiter.takeInterruptedTarget() == nil, "a finished snap leaves no target behind")

        // Two swipes within one snap: the second interrupts the first, whose
        // completion is then ignored; its target is handed over once.
        let stale = arbiter.begin(target: 2)
        arbiter.interrupt()
        precondition(!arbiter.isSettling)
        precondition(!arbiter.finish(stale), "the old completion must not reset the new swipe")
        precondition(arbiter.takeInterruptedTarget() == 2)
        precondition(arbiter.takeInterruptedTarget() == nil, "the target is handed over once")

        // The second swipe's own snap still completes, even if the stale
        // completion arrives after it started, and it clears any old hint.
        arbiter.interrupt()
        let current = arbiter.begin(target: 3)
        precondition(!arbiter.finish(stale))
        precondition(arbiter.finish(current))
        precondition(arbiter.takeInterruptedTarget() == nil)

        // A newer snap replaces an older one without an interrupt.
        let older = arbiter.begin(target: 4)
        let newer = arbiter.begin(target: 5)
        precondition(!arbiter.finish(older))
        precondition(arbiter.finish(newer))
        print("CircularWeekSettleArbiter tests passed")
    }
}
