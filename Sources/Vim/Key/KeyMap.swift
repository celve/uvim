/// A typed sequence that stands for one key, as Vim's `inoremap` has it.
public struct Mapping: Equatable, Sendable {
    /// Insert and Replace.
    public enum Mode: Sendable { case insert }

    public let mode: Mode
    /// Two tokens.
    public let from: [String]
    public let to: String
    /// Nanoseconds allowed from the first key to the second, by the events' clock.
    public let within: UInt64

    public static let jk = Mapping(mode: .insert, from: ["j", "k"], to: "<C-[>", within: 200_000_000)
}

/// Turns the keys of a mapping into its token before the grammar sees them; it keeps nothing, as the key that waits is held elsewhere.
public enum KeyMap {
    public struct Key: Equatable, Sendable {
        public let token: String
        /// When it was pressed, in uptime nanoseconds.
        public let time: UInt64

        public init(token: String, time: UInt64) { (self.token, self.time) = (token, time) }
    }

    public enum Step: Equatable, Sendable {
        /// As any other key; a pending one is the app's.
        case none
        /// It may begin a row: hold it.
        case begins(until: UInt64)
        /// It ends the row the pending key began: both are uvim's.
        case completes(to: String)
    }

    public static func step(pending: Key?, next: Key, isRepeat: Bool, in rows: [Mapping]) -> Step {
        guard !isRepeat else { return .none }
        if let pending, let row = rows.first(where: {
            $0.from == [pending.token, next.token] && next.time &- pending.time <= $0.within
        }) { return .completes(to: row.to) }
        return rows.first { $0.from.first == next.token }.map { .begins(until: next.time + $0.within) } ?? .none
    }
}
