/// When scroll keys on the chosen pane go, so that none meets what the last one still moves.
struct ScrollPace {
    /// A gesture ends this long after its last key: AppKit coasts on from one that ends sooner.
    static let pause = Duration.milliseconds(200)
    private var last: (way: NavReducer.Scroll.Way, settles: ContinuousClock.Instant)?

    mutating func went(_ scroll: NavReducer.Scroll, at now: ContinuousClock.Instant) {
        // Chromium tells some 50 ms late where a jump has put the frames, and AppKit can drop a jump within 10 ms of a gesture.
        last = (scroll.way, now + (scroll.way == .jump ? .milliseconds(100) : Self.pause + .milliseconds(40)))
    }

    /// Until when a key waits, nil for none. No gesture can take a jump, and AppKit and WebKit lock one to its axis.
    func wait(for scroll: NavReducer.Scroll, at now: ContinuousClock.Instant) -> ContinuousClock.Instant? {
        last.flatMap { $0.way != scroll.way && now < $0.settles ? $0.settles : nil }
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
