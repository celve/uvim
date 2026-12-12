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
    /// `editor:quill` on the field, as Slack's composer.
    public static let quill = EditorFacts(rawValue: 8)

    /// The facts a field's own DOM classes give; ProseMirror's reach the walk by `FieldSnapshot.Reads.proseMirror` instead.
    public init(classes: [String]) {
        switch Surface.editor(classes: classes) {
        case "editor-kit": self = .editorKit
        case "quill": self = .quill
        default: self = []
        }
    }

    /// Slack's composer, which drops a pasted lone line break and keeps one a U+200B follows, dropping the U+200B: measured
    /// in a plain line, a list item, a quote and a code block (softlash/LIN-3922).
    public static func dropsPastedBreak(editor: String?, origin: String?) -> Bool {
        editor == "quill" && origin == "app.slack.com"
    }

    /// Notion's table cells and code blocks, where a selection write reads back as written but the keys after it act from
    /// elsewhere or not at all (softlash/LIN-2048); a code block's field is told only by its parent's class.
    public static func keysOnly(editor: String?, classes: [String], parentClasses: [String]) -> Bool {
        editor == "notion" && (classes.contains("notion-table-cell-text") || parentClasses.contains("notion-code-block"))
    }
}
