/// The first key of a mapping, kept from the app until the next key or the time allowed says what it is.
public struct KeyHold<Event> {
    public private(set) var held: (key: KeyMap.Key, event: Event)?

    public init() {}

    /// The next key; `event` is nil where no mapping works, and `released` goes to the app before it.
    public mutating func key(
        _ next: KeyMap.Key?, isRepeat: Bool = false, event: Event?, in rows: [Mapping]
    ) -> (released: (key: KeyMap.Key, event: Event)?, step: KeyMap.Step) {
        let first = release()
        guard let next, let event else { return (first, .none) }
        let step = KeyMap.step(pending: first?.key, next: next, isRepeat: isRepeat, in: rows)
        if case .begins = step { held = (next, event) }
        return (first, step)
    }

    /// Ends the wait: the key is the app's after all.
    public mutating func release() -> (key: KeyMap.Key, event: Event)? {
        defer { held = nil }
        return held
    }
}
