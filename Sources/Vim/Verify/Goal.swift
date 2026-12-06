/// What a command's plan predicts the field reads once it has run, in the snapshot's model offsets: the planner's simulated
/// field at the end of planning.
public struct Goal: Equatable, Sendable {
    /// Nil where the plan cannot say, as after `u`, blind typing or a put from the pasteboard.
    public let text: String?

    /// Nil where the plan cannot say where the caret or selection lands.
    public let selection: Range<Int>?

    /// The range the plan's first edit replaces, in the snapshot's text: where a selection that did nothing may still be.
    public let acted: Range<Int>?

    /// Settles stopped checking the length, as around Chromium's empty paragraphs, so the text may differ in ways the model expects.
    public let unsureLength: Bool

    public init(text: String?, selection: Range<Int>?, acted: Range<Int>? = nil, unsureLength: Bool = false) {
        self.text = text
        self.selection = selection
        self.acted = acted
        self.unsureLength = unsureLength
    }
}

extension PhysicalPlanner.Context {
    var goal: Goal {
        let predicted = unknown.contains(.selection) || selectionOpaque ? nil : selection
        return Goal(text: text, selection: text == nil ? nil : predicted, acted: firstEdit, unsureLength: unknown.contains(.length))
    }
}
