/// A key, or two letters, that change uvim's mode, with their rules: `table` is the one place that lists them, for Vim and navigation alike.
public struct ModeTrigger: Equatable, Sendable {
    public enum ID: CaseIterable, Sendable { case navigation, controlBracket, escape, jk }

    public enum Target: Sendable { case normalMode, navigation }

    public enum Scope: Sendable {
        /// A text field uvim works in, or the window it drives in an app set to Force.
        case textField
        case anywhere
    }

    /// What becomes of letters an input method holds pending.
    public enum Composing: Sendable {
        /// The key goes to the app, whose input method cancels them.
        case cancels
        /// They are committed as typed, and the mode changes.
        case commits
        /// They stay as they are.
        case leaves
        /// The trigger is off while an input method is selected, as its letters may begin a syllable.
        case off
    }

    /// Where the key goes in the mode it enters, with nothing half-typed.
    public enum Idle: Sendable { case app, uvim }

    /// One press: a key by its place on the keyboard or by what it types.
    public struct Press: Equatable, Sendable {
        let keyCode: Int
        var types: Unicode.Scalar?
        var needs: Mods = []
        var allows: Mods = []

        func matches(keyCode: Int, mods: Mods, characters: String) -> Bool {
            mods.isSuperset(of: needs) && mods.isSubset(of: needs.union(allows))
                && (keyCode == self.keyCode || types != nil && characters.unicodeScalars.first == types)
        }
    }

    public enum Keys: Equatable, Sendable {
        case press(Press)
        /// The first letter is held back for up to `within` nanoseconds, in Insert and Replace mode alone.
        case letters(String, String, within: UInt64)
    }

    public let id: ID
    public let keys: Keys
    /// How Vim's keys name it, where `jk` stands for ⌃[ as `inoremap jk <C-[>` has it.
    public let token: String
    public let enters: Target
    public let scope: Scope
    public let composing: Composing
    public let idle: Idle

    /// A key that two rows match is the earlier one's.
    public static let table = [
        ModeTrigger(
            id: .navigation, keys: .press(Press(keyCode: 42, needs: .control)), token: "<C-\\>",
            enters: .navigation, scope: .anywhere, composing: .leaves, idle: .uvim
        ),
        // ⌥ is allowed because some layouts, German among them, need it to type `[`.
        ModeTrigger(
            id: .controlBracket, keys: .press(Press(keyCode: 33, types: "\u{1B}", needs: .control, allows: [.option, .shift, .fn])),
            token: "<C-[>", enters: .normalMode, scope: .textField, composing: .commits, idle: .uvim
        ),
        ModeTrigger(
            id: .escape, keys: .press(Press(keyCode: 53, allows: [.control, .shift, .fn])), token: "<Esc>",
            enters: .normalMode, scope: .textField, composing: .cancels, idle: .app
        ),
        ModeTrigger(
            id: .jk, keys: .letters("j", "k", within: 200_000_000), token: "<C-[>",
            enters: .normalMode, scope: .textField, composing: .off, idle: .uvim
        ),
    ]

    public static func pressed(
        keyCode: Int, mods: Mods, characters: String, among enabled: Set<ID> = Set(ID.allCases)
    ) -> ModeTrigger? {
        table.first {
            guard enabled.contains($0.id), case .press(let press) = $0.keys else { return false }
            return press.matches(keyCode: keyCode, mods: mods, characters: characters)
        }
    }

    /// The trigger `letter` may end after `held`, or else begin.
    public static func lettered(_ letter: String, after held: String?, among enabled: Set<ID>) -> ModeTrigger? {
        let rows = table.filter { enabled.contains($0.id) }
        return rows.first { if case .letters(held, letter, _) = $0.keys { true } else { false } }
            ?? rows.first { if case .letters(letter, _, _) = $0.keys { true } else { false } }
    }

    /// Whether it works where the key goes; each of its letters has to ask, as either answer can change between them.
    public func works(inField: Bool, methodSelected: Bool) -> Bool {
        (scope == .anywhere || inField) && !(composing == .off && methodSelected)
    }

    /// How long a letter that may begin a trigger is held, nil for any other.
    public static func limit(after letter: String, among enabled: Set<ID>) -> UInt64? {
        table.lazy.compactMap {
            guard enabled.contains($0.id), case .letters(letter, _, let limit) = $0.keys else { return nil }
            return limit
        }.first
    }

    /// The trigger two letters make, `elapsed` nanoseconds apart.
    public static func typed(_ first: String, _ second: String, after elapsed: UInt64, among enabled: Set<ID>) -> ModeTrigger? {
        table.first {
            guard enabled.contains($0.id), case .letters(first, second, let limit) = $0.keys else { return false }
            return elapsed <= limit
        }
    }

    /// The first row Vim's keys name by `token`.
    public static func named(_ token: String) -> ModeTrigger? { table.first { $0.token == token } }
}
