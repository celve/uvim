enum Classifier {
    enum Verdict: Equatable {
        case target(Clickable.Kind)
        case never
        /// The element's actions decide.
        case ambiguous
    }

    static func verdict(role: String?, subrole: String?, inWebContent: Bool) -> Verdict {
        switch role {
        case "AXButton": .target(.button)
        case "AXLink": .target(.link)
        case "AXCheckBox": .target(.checkbox)
        case "AXPopUpButton", "AXMenuButton", "AXMenuItem", "AXMenuBarItem": .target(.menu)
        case "AXRadioButton": .target(subrole == "AXTabButton" ? .tab : .control)
        case "AXDisclosureTriangle", "AXSlider", "AXIncrementor", "AXColorWell": .target(.control)
        case "AXTextField", "AXTextArea", "AXComboBox": .target(.field)
        // A web table's rows are layout until they list a press; a web tree's are its items.
        case "AXRow", "AXCell": inWebContent && subrole != "AXOutlineRow" ? .ambiguous : .target(.row)
        // Native containers list AXShowMenu, and some AXPress, for the view as a whole.
        case nil, "AXApplication", "AXWindow", "AXSheet", "AXPopover", "AXMenu", "AXMenuBar", "AXToolbar", "AXTabGroup",
             "AXSplitGroup", "AXSplitter", "AXScrollArea", "AXScrollBar", "AXWebArea", "AXTable", "AXOutline", "AXList",
             "AXBrowser", "AXColumn": .never
        default: .ambiguous
        }
    }

    static func isClickable(role: String?, inWebContent: Bool, actions: [String], isFocusable: () -> Bool) -> Bool {
        if actions.contains("AXPress") { return !inWebContent || role != "AXGroup" || isFocusable() }
        // Web engines list AXShowMenu on every node, and AppKit on plain labels.
        return actions.contains("AXShowMenu") && !inWebContent && role != "AXStaticText"
    }
}
