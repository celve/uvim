// The app's Vim framework links Core; `make test` builds Surface into the same module, where there is no Core to import.
#if canImport(Core)
import Core
#endif

/// The editor facts in scope for a field, each from DOM classes: they choose the structure its walk reads and the rows of its
/// `Navigation` (softlash/LIN-2329 field-model.md §5 L4).
public struct EditorFacts: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// `editor:prosemirror` on the field: a root rule is a node every arrow selects first, two rules have a gap cursor between
    /// them, and a root table's cells are lines in row order (softlash/LIN-2048, shared by Linear and Tiptap).
    public static let proseMirror = EditorFacts(rawValue: 1)
    /// A root block carries one of Linear's own classes: its stops between blocks, and its own keys at rules and tables.
    public static let linear = EditorFacts(rawValue: 2)
    /// `editor:editor-kit` on the field, Lark's composer: ⌃A and ⌃E are its own commands, which ignore ⇧ (LIN-1975).
    public static let editorKit = EditorFacts(rawValue: 4)
    /// Slack's composer, from the bound surface (`isSlackComposer`), never from classes alone.
    public static let slackComposer = EditorFacts(rawValue: 8)
    /// Spotlight's search field, from the bound surface (`isSpotlight`).
    public static let spotlight = EditorFacts(rawValue: 16)

    /// The facts a field's own DOM classes give; ProseMirror's reach the walk by `FieldSnapshot.Reads.proseMirror` instead.
    public init(classes: [String]) {
        self = Surface.editor(classes: classes) == "editor-kit" ? .editorKit : []
    }

    /// Slack's composer, which drops a pasted lone line break and keeps one a U+200B follows, dropping the U+200B: measured
    /// in a plain line, a list item, a quote and a code block (softlash/LIN-3922).
    public static func isSlackComposer(editor: String?, origin: String?) -> Bool {
        editor == "quill" && origin == "app.slack.com"
    }

    /// Spotlight's search field, which shows no selection while it suggests a completion. The suggestion is in no attribute of the
    /// field, and goes once ← moves the caret or collapses a selection, for as long as the text stays (softlash/LIN-4783).
    public static func isSpotlight(engine: Surface.Engine?, identifier: String?) -> Bool {
        engine == .appkit && identifier == "SpotlightSearchField"
    }

    /// Notion's table cells and code blocks, where a selection write reads back as written but the keys after it act from
    /// elsewhere or not at all (softlash/LIN-2048); a code block's field is told only by its parent's class.
    public static func keysOnly(editor: String?, classes: [String], parentClasses: [String]) -> Bool {
        editor == "notion" && (classes.contains("notion-table-cell-text") || parentClasses.contains("notion-code-block"))
    }
}
