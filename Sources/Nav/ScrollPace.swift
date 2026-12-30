/// When scroll keys on the chosen pane go, so that none meets what the last one still moves.
struct ScrollPace {
    typealias Instant = ContinuousClock.Instant
    /// A gesture ends this long after its last key: AppKit coasts on from one that ends sooner.
    static let pause = Duration.milliseconds(200)
    /// AppKit swallows a gesture that begins some 20 ms after another's end.
    static let rest = Duration.milliseconds(50)
    private var last: (way: NavReducer.Scroll.Way, isHeld: Bool, settles: Instant)?

    mutating func went(_ scroll: NavReducer.Scroll, at now: Instant) {
        // Soon after a gesture, Chromium holds a jump back for 100 ms, and tells some 20 later where it has put the frames.
        last = (scroll.way, scroll.way != .jump, now + Self.pause + (scroll.way == .jump ? .zero : Self.rest))
    }

    mutating func ended(at now: Instant) {
        last?.isHeld = false
        last?.settles = now + Self.rest
    }

    /// Until when a key waits, nil for none. No gesture can take a jump, and AppKit and WebKit lock one to its axis.
    func wait(for scroll: NavReducer.Scroll, at now: Instant) -> Instant? {
        guard let last, now < last.settles, last.way != scroll.way || !last.isHeld && scroll.way != .jump else { return nil }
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

extension [NavReducer.Scroll] {
    /// Adds a key to those that wait; a jump makes all but the sideways ones before it needless.
    mutating func queue(_ scroll: NavReducer.Scroll) {
        if scroll.way == .jump { removeAll { $0.way != .sideways } }
        append(scroll)
    }
}
