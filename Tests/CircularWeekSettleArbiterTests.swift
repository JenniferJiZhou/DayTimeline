// A snap's completion must not act once a newer swipe has taken over.

@main
enum CircularWeekSettleArbiterTests {
    static func main() {
        var arbiter = CircularWeekSettleArbiter()
        arbiter.interrupt() // interrupting while idle is a no-op
        precondition(!arbiter.isSettling)

        // A snap that finishes undisturbed runs its completion once.
        let first = arbiter.begin()
        precondition(arbiter.isSettling)
        precondition(arbiter.finish(first))
        precondition(!arbiter.finish(first), "a completion runs only once")
        precondition(!arbiter.isSettling)

        // Two swipes within 0.2 s: the second interrupts the first snap,
        // so the first snap's completion is ignored.
        let stale = arbiter.begin()
        arbiter.interrupt()
        precondition(!arbiter.isSettling)
        precondition(!arbiter.finish(stale), "the old completion must not reset the new swipe")

        // The second swipe's own snap still completes, even if the stale
        // completion arrives after it started.
        let current = arbiter.begin()
        precondition(!arbiter.finish(stale))
        precondition(arbiter.finish(current))

        // A newer snap replaces an older one without an interrupt.
        let older = arbiter.begin()
        let newer = arbiter.begin()
        precondition(!arbiter.finish(older))
        precondition(arbiter.finish(newer))
        print("CircularWeekSettleArbiter tests passed")
    }
}
