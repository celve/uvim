/// When scroll keys on the chosen pane go, so that none meets what the last one still moves.
struct ScrollPace {
    /// A gesture ends this long after its last key: AppKit coasts on from one that ends sooner.
    static let pause = Duration.milliseconds(200)
    private var last: (way: NavReducer.Scroll.Way, settles: ContinuousClock.Instant)?
    private var ended: ContinuousClock.Instant?

    mutating func went(_ scroll: NavReducer.Scroll, at now: ContinuousClock.Instant) {
        // Chromium tells up to 155 ms late where a jump has put the frames.
        last = (scroll.way, now + .milliseconds(scroll.way == .jump ? 200 : 240))
    }

    mutating func ended(at now: ContinuousClock.Instant) { ended = now }

    /// Until when a key waits, nil for none. AppKit and WebKit lock a gesture to its axis, and no gesture can take a jump, which AppKit drops for 100 ms after one.
    func wait(for scroll: NavReducer.Scroll, at now: ContinuousClock.Instant) -> ContinuousClock.Instant? {
        let until = scroll.way == .jump ? ended.map { $0 + .milliseconds(130) } : last.flatMap { $0.way == scroll.way ? nil : $0.settles }
        return until.flatMap { now < $0 ? $0 : nil }
    }
}

extension NavReducer.Scroll {
    enum Way { case vertical, sideways, jump }
    var way: Way {
        switch self {
        case .down, .up, .halfDown, .halfUp: .vertical
        case .left, .right: .sideways
        case .top, .bottom: .jump
        }
    }
}

extension [NavReducer.Scroll] {
    /// Adds a key to those that wait; a jump makes all but the sideways ones before it needless.
    mutating func queue(_ scroll: NavReducer.Scroll) {
        if scroll.way == .jump { removeAll { $0.way != .sideways } }
        append(scroll)
    }
}
