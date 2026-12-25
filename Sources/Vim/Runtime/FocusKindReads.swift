import ApplicationServices
import Core

enum FocusKindReads {
    /// No call past the gate's own for a text field; elsewhere one or two, and two more in a page that has a caret.
    static func kind(of element: AXUIElement, gate: FieldProber.FieldGate) -> FocusKind {
        guard let role = gate.role, !gate.isTextual, !gate.isSecure else {
            return FocusKind.of(FocusKind.Reading(role: gate.role, isSecure: gate.isSecure, inEditable: gate.isTextual))
        }
        let reads = AX.attributes(["AXEditableAncestor", kAXSelectedTextMarkerRangeAttribute], of: element)
        var reading = FocusKind.Reading(role: role, isWeb: gate.isWebElement, inEditable: has(reads, 0))
        if gate.isWebElement, FocusKind.pageParts.contains(role) {
            reading.valueSettable = AX.settability(kAXValueAttribute, of: element)
        }
        // The page itself is nobody's suggestion, so a caret left behind in an editor says nothing against it.
        if gate.isWebElement, role != "AXWebArea" { reading.caretInEditable = caretInEditable(reads, of: element) }
        return FocusKind.of(reading)
    }

    private static func caretInEditable(_ reads: AX.AttributeBatch, of element: AXUIElement) -> Bool? {
        guard let selection = reads.textMarkerRange(1) else { return has(reads, 1) == false ? false : nil }
        guard let node = AX.caretNode(selection: selection, in: element) else { return nil }
        return has(AX.attributes(["AXEditableAncestor"], of: node), 0)
    }

    /// Whether a slot holds a value; nil when its read failed.
    private static func has(_ reads: AX.AttributeBatch, _ index: Int) -> Bool? {
        switch reads.error(index) {
        case .noValue, .attributeUnsupported: false
        case nil: true
        default: nil
        }
    }
}
