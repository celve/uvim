import ApplicationServices
import Core

enum FocusKindReads {
    /// Up to two round trips past the gate's own, none for a text field.
    static func kind(of element: AXUIElement, gate: FieldProber.FieldGate) -> FocusKind {
        guard let role = gate.role, !gate.isTextual, !gate.isSecure else {
            return FocusKind.of(FocusKind.Reading(role: gate.role, isSecure: gate.isSecure, inEditable: gate.isTextual))
        }
        let ancestor = AX.attributes(["AXEditableAncestor"], of: element)
        let inEditable: Bool? = switch ancestor.error(0) {
        case .noValue, .attributeUnsupported: false
        case nil: true
        default: nil
        }
        let settable = FocusKind.containers.contains(role) ? AX.settability(kAXValueAttribute, of: element) : false
        return FocusKind.of(FocusKind.Reading(role: role, inEditable: inEditable, valueSettable: settable))
    }
}
