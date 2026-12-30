/// When scroll keys on the chosen pane go, so that none meets what the last one still moves.
struct ScrollPace {
    /// A gesture ends this long after its last key: AppKit coasts on from one that ends sooner.
    static let pause = Duration.milliseconds(200)
    private var last: (isJump: Bool, settles: ContinuousClock.Instant)?

    mutating func went(_ scroll: NavReducer.Scroll, at now: ContinuousClock.Instant) {
        // Soon after a gesture, Chromium holds a jump back for 100 ms, and tells some 20 later where it has put the frames.
        last = (scroll.isJump, now + Self.pause + (scroll.isJump ? .zero : .milliseconds(60)))
    }

    /// Until when a key waits, nil for none. No gesture can take a jump, and what it holds may have left the point.
    func wait(for scroll: NavReducer.Scroll, at now: ContinuousClock.Instant) -> ContinuousClock.Instant? {
        last.flatMap { $0.isJump != scroll.isJump && now < $0.settles ? $0.settles : nil }
    }
}

extension NavReducer.Scroll {
    var isJump: Bool { self == .top || self == .bottom }
}

extension [NavReducer.Scroll] {
    /// Adds a key to those that wait; a jump makes all but the sideways ones before it needless.
    mutating func queue(_ scroll: NavReducer.Scroll) {
        if scroll.isJump { removeAll { $0 != .left && $0 != .right } }
        append(scroll)
    }
}
