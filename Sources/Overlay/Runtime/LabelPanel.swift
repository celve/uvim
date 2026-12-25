import AppKit

/// One screen's labels, a layer each: a view drawn as a whole would cost the screen's every pixel.
final class LabelPanel: NSPanel {
    private var shown: [(text: String, layer: CALayer)] = []

    init(screen: NSRect) {
        super.init(contentRect: screen, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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

    /// `screen` is this panel's frame in the labels' coordinates.
    func show(_ labels: [OverlayLabel], isPartial: Bool, on screen: CGRect) {
        contentView?.layer?.sublayers = nil
        shown = []
        guard !labels.isEmpty else { return orderOut(nil) }
        let scale = backingScaleFactor, sheet = art.sheet(of: labels.map(\.text) + (isPartial ? ["partial"] : []))
        var places = LabelLayout.places(for: zip(labels, sheet.cells).map { ($0.target, $1.size) }, on: screen)
        if isPartial, let mark = sheet.cells.last {
            places.append(LabelLayout.markPlace(mark.size, targets: labels.map(\.target), on: screen, avoiding: places))
        }
        for (index, cell) in sheet.cells.enumerated() {
            let layer = CALayer()
            layer.show(cell, of: sheet.image, scale: scale)
            layer.frame = LabelLayout.flipped(places[index].offsetBy(dx: -screen.minX, dy: -screen.minY), firstScreenHeight: screen.height)
            contentView?.layer?.addSublayer(layer)
            if index < labels.count {
                shown.append((labels[index].text, layer))
            } else {
                // The mark is under the labels, so that on a screen with no room left it still hides no key.
                layer.zPosition = -1
            }
        }
        orderFrontRegardless()
    }

    func narrow(to typed: String) {
        shown.forEach { $0.layer.isHidden = !$0.text.hasPrefix(typed) }
        let left = shown.filter { !$0.layer.isHidden }
        let sheet = art.sheet(of: left.map(\.text), typed: typed.count)
        for (label, cell) in zip(left, sheet.cells) {
            label.layer.show(cell, of: sheet.image, scale: backingScaleFactor)
        }
    }

    private var art: LabelArt {
        LabelArt(isDark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, scale: backingScaleFactor)
    }
}
