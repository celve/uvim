import ApplicationServices
import Core
import Foundation

extension Fixture {
    public enum RecordingError: Error { case missingWindow, missingStack, incompleteRead }

    // Record vocabulary, never app-defined strings, even in custom roles and actions.
    private static let roles = Set("""
    AXApplication AXWindow AXSheet AXPopover AXMenu AXMenuBar AXToolbar AXTabGroup AXSplitGroup AXSplitter
    AXScrollArea AXScrollBar AXWebArea AXTable AXOutline AXList AXBrowser AXColumn AXButton AXLink AXCheckBox
    AXPopUpButton AXMenuButton AXMenuItem AXMenuBarItem AXRadioButton AXDisclosureTriangle AXSlider AXIncrementor
    AXColorWell AXTextField AXTextArea AXComboBox AXRow AXCell AXGroup AXStaticText AXImage AXHeading AXUnknown
    AXProgressIndicator AXValueIndicator AXGrid AXLayoutArea AXLayoutItem AXRadioGroup AXListMarker AXLevelIndicator
    """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let subroles = ["AXStandardWindow", "AXDialog", "AXTabButton", "AXOutlineRow", "AXSecureTextField",
                                   "AXSearchField", "AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"]
    private static let actions = ["AXPress", "AXShowMenu", "AXPick", "AXConfirm", "AXCancel", "AXIncrement", "AXDecrement", "AXRaise"]

    /// A complete walk through AXChildren, including off-screen nodes and repeated references.
    public static func record(pid: pid_t) throws -> Fixture {
        let reader = AXReader(deadline: .now + .seconds(120), messagingTimeout: 1)
        let source = LiveSource(reader: reader)
        source.askForFullTree(of: pid)
        guard source.focusedWindow(of: pid) != nil else { throw RecordingError.missingWindow }
        // Electron supplies script handlers about two seconds after the request.
        Thread.sleep(forTimeInterval: 2.5)
        guard let window = source.focusedWindow(of: pid), let frame = window.frame else { throw RecordingError.missingWindow }
        let screens = AX.displayBounds()
        let hits = HitTests(limit: .max, isExpired: { reader.pastDeadline }, window: ScreenWindows.number)
        guard let above = ScreenWindows.occluders(above: frame, of: pid, screens: screens, hits: hits)?.above else {
            throw RecordingError.missingStack
        }
        var windows = above.map {
            Window(frame: $0.window, isSameApp: $0.isSameApp, drawn: $0.drawn.count == 1 ? $0.drawn[0] : nil,
                   pieces: $0.drawn.count == 1 ? nil : $0.drawn)
        }
        windows.append(Window(frame: frame, isTarget: true))
        var elements = [String: Element]()
        var pending = [window.element], names = [window.element: "0"]
        func name(_ child: AXUIElement) -> String {
            if let known = names[child] { return known }
            let id = String(names.count)
            names[child] = id
            pending.append(child)
            return id
        }
        let keys = [kAXRoleAttribute, kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute,
                    kAXChildrenAttribute, AX.chromiumNodeIDAttribute, "AXDOMIdentifier"]
        while let node = pending.popLast() {
            let batch = reader.attributes(keys, of: node)
            guard let role = batch.string(0), batch.error(5) != .cannotComplete else { throw RecordingError.incompleteRead }
            let children = batch.elements(5) ?? []
            let listed = reader.actions(of: node).filter(actions.contains)
            elements[names[node]!] = Element(
                role: roles.contains(role) ? role : "AXUnknown", subrole: batch.string(1).flatMap { subroles.contains($0) ? $0 : nil },
                frame: batch.frame(position: 2, size: 3), enabled: batch.bool(4),
                focusable: reader.isSettable(kAXFocusedAttribute, of: node) ? true : nil,
                actions: listed.isEmpty ? nil : listed, children: children.isEmpty ? nil : children.map(name),
                isWebNode: batch.string(7) == nil ? nil : true, isChromium: batch.string(6) == nil ? nil : true
            )
        }
        guard !reader.pastDeadline else { throw RecordingError.incompleteRead }
        return Fixture(screens: screens, windows: windows, root: "0", elements: elements)
    }
}
