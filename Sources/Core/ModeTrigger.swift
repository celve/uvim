/// A key that changes uvim's mode, with its rules: `table` is the one place that lists them, for Vim and navigation alike.
public struct ModeTrigger: Equatable, Sendable {
    public enum ID: CaseIterable, Sendable { case navigation, controlBracket, escape }

    public enum Target: Sendable { case normalMode, navigation }

    public enum Scope: Sendable { case textField, anywhere }

    /// What becomes of letters an input method holds pending.
    public enum Composing: Sendable {
        /// The key goes to the app, whose input method cancels them.
        case cancels
        /// They are committed as typed, and the mode changes.
        case commits
        /// They stay as they are.
        case leaves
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

    public let id: ID
    public let press: Press
    /// How Vim's keys name it.
    public let token: String
    public let enters: Target
    public let scope: Scope
    public let composing: Composing
    public let idle: Idle

    /// A key that two rows match is the earlier one's.
    public static let table = [
        ModeTrigger(
            id: .navigation, press: Press(keyCode: 42, needs: .control), token: "<C-\\>",
            enters: .navigation, scope: .anywhere, composing: .leaves, idle: .uvim
        ),
        // ⌥ is allowed because some layouts, German among them, need it to type `[`.
        ModeTrigger(
            id: .controlBracket, press: Press(keyCode: 33, types: "\u{1B}", needs: .control, allows: [.option, .shift, .fn]),
            token: "<C-[>", enters: .normalMode, scope: .textField, composing: .commits, idle: .uvim
        ),
        ModeTrigger(
            id: .escape, press: Press(keyCode: 53, allows: [.control, .shift, .fn]), token: "<Esc>",
            enters: .normalMode, scope: .textField, composing: .cancels, idle: .app
        ),
    ]

    public static func pressed(
        keyCode: Int, mods: Mods, characters: String, among enabled: Set<ID> = Set(ID.allCases)
    ) -> ModeTrigger? {
        table.first { enabled.contains($0.id) && $0.press.matches(keyCode: keyCode, mods: mods, characters: characters) }
    }

    /// The row Vim's keys name by `token`.
    public static func named(_ token: String) -> ModeTrigger? { table.first { $0.token == token } }
}
