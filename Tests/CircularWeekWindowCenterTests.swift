import CoreGraphics

// The three live week pages stay put during an ordinary swipe in either
// direction, always include both weeks on screen, and re-centre on the week
// the page settles on.

@main
enum CircularWeekWindowCenterTests {
    static func main() {
        func onScreen(_ position: CGFloat) -> Set<Int> {
            let leading = Int(floor(position))
            return position == CGFloat(leading) ? [leading] : [leading, leading + 1]
        }

        // At rest on week 0, a swipe toward an earlier week keeps the window:
        // this used to swap pages as soon as the position went below 0.
        for position in stride(from: CGFloat(0), through: -0.99, by: -0.07) {
            precondition(CircularWeekCarouselPolicy.windowCenter(current: 0, position: position, settled: false) == 0)
        }
        // ...and so does a swipe toward a later week.
        for position in stride(from: CGFloat(0), through: 0.99, by: 0.07) {
            precondition(CircularWeekCarouselPolicy.windowCenter(current: 0, position: position, settled: false) == 0)
        }
        // Landing re-centres on the settled week, also for day positions.
        precondition(CircularWeekCarouselPolicy.windowCenter(current: 0, position: -1, settled: true) == -1)
        precondition(CircularWeekCarouselPolicy.windowCenter(current: 0, position: 1, settled: true) == 1)
        precondition(CircularWeekCarouselPolicy.windowCenter(current: 0, position: 3.0 / 7.0, settled: true) == 0)
        precondition(CircularWeekCarouselPolicy.windowCenter(current: 0, position: -4.0 / 7.0, settled: true) == -1)

        // A chained glide past the window moves it, keeping the spare page
        // ahead in the direction of travel.
        precondition(CircularWeekCarouselPolicy.windowCenter(current: 0, position: 1.2, settled: false) == 2)
        precondition(CircularWeekCarouselPolicy.windowCenter(current: 0, position: -1.2, settled: false) == -2)

        // Whatever happens, both weeks on screen are always live.
        for current in -3...3 {
            for step in -60...60 {
                let position = CGFloat(step) / 20
                for settled in [false, true] {
                    let center = CircularWeekCarouselPolicy.windowCenter(current: current, position: position, settled: settled)
                    let live = Set(CircularWeekCarouselPolicy.liveIndices(center: center))
                    precondition(onScreen(position).isSubset(of: live), "\(position) from \(current) settled=\(settled)")
                }
            }
        }
        print("CircularWeekWindowCenter tests passed")
    }
}
