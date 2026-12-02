import CoreGraphics

/// A field a page types into while it draws the document somewhere AX cannot read, as Google Docs does on its canvas: what
/// the field holds is none of the document, so it is no field uvim can read, rather than an empty one (LIN-3459).
public enum StandInField {
    /// No wider or taller than this, in points, a field shows no line of text; Docs' measured 625×1 in Chrome 158.
    public static let hiddenExtent: CGFloat = 1

    /// A text area holding nothing, or only characters drawn as nothing, that nobody can see, in a frame's blank page.
    /// `inBlankPage` is a walk up the tree, so it is asked last.
    public static func matches(
        role: String?, value: String?, frame: CGRect?, displays: () -> [CGRect], inBlankPage: () -> Bool
    ) -> Bool {
        guard role == "AXTextArea", let value, value.allSatisfy(TextModel.isInvisible), let frame,
              isHidden(frame, displays: displays) else { return false }
        return inBlankPage()
    }

    /// Too small to show a line, or on no display; with no displays read, only the first.
    static func isHidden(_ frame: CGRect, displays: () -> [CGRect]) -> Bool {
        if frame.width <= hiddenExtent || frame.height <= hiddenExtent { return true }
        let screens = displays()
        return !screens.isEmpty && !screens.contains { $0.intersects(frame) }
    }
}

public extension CapabilityProfile {
    /// What a probe's reads prove and its settable flags claim; a stand-in's answer only for the hidden field, so none count.
    static func probed(
        text: Bool, caret: Bool, length: Bool, selectedText: Bool, standIn: Bool,
        settable: () -> (selection: Bool, insert: Bool)
    ) -> CapabilityProfile {
        guard !standIn else { return CapabilityProfile(available: []) }
        var available: Set<Capability> = []
        if text { available.insert(.readText) }
        if caret { available.insert(.readCaret) }
        if length { available.insert(.readLength) }
        if selectedText { available.insert(.readSelectedText) }
        let writes = settable()
        if writes.selection { available.insert(.writeSelection) }
        if writes.insert { available.insert(.insertText) }
        // No read can try a key; the settle after one is its trial.
        if text, caret { available.formUnion(Capability.nativeKeys) }
        return CapabilityProfile(available: available)
    }
}
