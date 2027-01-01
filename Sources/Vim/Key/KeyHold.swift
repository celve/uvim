#if canImport(Core)
import Core
#endif

/// The first letter of a typed trigger such as `jk`, kept from the app until the next key or the time allowed says what it is.
public struct KeyHold<Event> {
    public struct Key {
        public let token: String
        public let event: Event
    }

    public enum Verdict {
        /// The key is as any other.
        case pass
        /// The key is kept, for this many nanoseconds.
        case hold(UInt64)
        /// The key ends the trigger `first` began.
        case enter(ModeTrigger, first: Key)
    }

    public private(set) var held: Key?
    private var heldAt: UInt64 = 0

    public init() {}

    /// The next key, at `time` by the events' clock; `released` goes to the app before it, and `event` is nil where it may not be held.
    public mutating func key(
        _ token: String?, isRepeat: Bool = false, at time: UInt64, event: Event?, among enabled: Set<ModeTrigger.ID>
    ) -> (released: Key?, verdict: Verdict) {
        let first = release()
        guard let token, !isRepeat else { return (first, .pass) }
        if let first, let trigger = ModeTrigger.typed(first.token, token, after: time &- heldAt, among: enabled) {
            return (nil, .enter(trigger, first: first))
        }
        guard let event, let limit = ModeTrigger.limit(after: token, among: enabled) else { return (first, .pass) }
        held = Key(token: token, event: event)
        heldAt = time
        return (first, .hold(limit))
    }

    /// Ends the wait: the letter is the app's after all.
    public mutating func release() -> Key? {
        defer { held = nil }
        return held
    }
}
