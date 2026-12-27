import AppKit

/// A clear panel over every app's windows, full-screen ones too, which takes no click, key or focus.
class ClickThroughPanel: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        // A panel otherwise hides while its app is inactive, as an agent app mostly is.
        hidesOnDeactivate = false
        animationBehavior = .none
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView?.layer = CALayer()
        contentView?.wantsLayer = true
    }
}
