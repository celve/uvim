/// What has focus, as far as a key without modifiers is concerned: only `.other` leaves it free for navigation.
public enum FocusKind: Equatable, Sendable {
    case boundField
    /// A field Vim is not driving, and everything not known to take no text.
    case unboundEditable
    case secure
    case other

    /// Long enough for focus to land after the key, click or app switch that moved it.
    static let settling = 0.1

    /// What the focused element answers; nil where a read failed.
    struct Reading {
        var role: String?
        var isSecure = false
        /// It lies in an editable element, or is one.
        var inEditable: Bool? = false
        /// Read for `containers` alone, as a check box or a slider has a settable value too.
        var valueSettable: Bool? = false
    }

    /// Roles that take no text whatever is in them.
    private static let controls: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXDisclosureTriangle", "AXSlider",
        "AXTabGroup", "AXList", "AXTable", "AXOutline", "AXBrowser", "AXRow", "AXImage", "AXHeading", "AXStaticText", "AXToolbar",
        "AXSplitGroup", "AXScrollArea", "AXScrollBar",
    ]

    /// Roles a page or an app also gives to what it edits, told by a settable value: Safari's editable page is an `AXWebArea`.
    static let containers: Set<String> = ["AXWebArea", "AXGroup", "AXCell", "AXWindow", "AXSheet"]

    static func of(_ reading: Reading) -> FocusKind {
        if reading.isSecure { return .secure }
        guard let role = reading.role, reading.inEditable == false,
              controls.contains(role) || containers.contains(role) && reading.valueSettable == false else { return .unboundEditable }
        return .other
    }

    /// `read` as it stands for the key in hand: `.other` holds only in the front app, read `settled` seconds after focus last could move.
    static func current(_ read: FocusKind?, settled: Double, inFront: @autoclosure () -> Bool) -> FocusKind {
        guard let read else { return .unboundEditable }
        return read != .other || settled >= settling && inFront() ? read : .unboundEditable
    }
}
