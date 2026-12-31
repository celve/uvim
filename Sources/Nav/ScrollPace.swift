/// When scroll keys on a chosen web pane go, so that none meets what the last one still moves.
struct ScrollPace {
    /// A gesture ends this long after its last key: WebKit coasts on from one that ends sooner.
    static let pause = Duration.milliseconds(200)
    private var last: (way: NavReducer.Scroll.Way, settles: ContinuousClock.Instant)?

    mutating func went(_ scroll: NavReducer.Scroll, at now: ContinuousClock.Instant) {
        // Chromium tells up to 155 ms late where a jump has put the frames.
        last = (scroll.way, now + .milliseconds(scroll.way == .jump ? 200 : 240))
    }

    /// Until when a key waits, nil for none: WebKit locks a gesture to its axis, but a jump goes by itself.
    func wait(for scroll: NavReducer.Scroll, at now: ContinuousClock.Instant) -> ContinuousClock.Instant? {
        guard let last, scroll.way != .jump, scroll.way != last.way, now < last.settles else { return nil }
        return last.settles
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
