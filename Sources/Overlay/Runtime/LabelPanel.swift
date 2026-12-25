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
        shown.forEach { $0.layer.removeFromSuperlayer() }
        shown = []
        guard !labels.isEmpty else { return orderOut(nil) }
        let art = art
        var drawings = labels.map { art.drawing(of: $0.text) }
        var places = LabelLayout.places(for: zip(labels, drawings).map { ($0.target, $1.size) }, on: screen)
        if isPartial {
            let mark = art.drawing(of: "partial")
            places.append(LabelLayout.markPlace(mark.size, targets: labels.map(\.target), on: screen, avoiding: places))
            drawings.append(mark)
        }
        for (index, drawing) in drawings.enumerated() {
            let layer = CALayer()
            layer.contentsScale = backingScaleFactor
            layer.contents = drawing.image
            layer.frame = LabelLayout.flipped(places[index].offsetBy(dx: -screen.minX, dy: -screen.minY), firstScreenHeight: screen.height)
            contentView?.layer?.addSublayer(layer)
            if index < labels.count { shown.append((labels[index].text, layer)) }
        }
        orderFrontRegardless()
    }

    func narrow(to typed: String) {
        let art = art
        for (text, layer) in shown {
            layer.isHidden = !text.hasPrefix(typed)
            if !layer.isHidden { layer.contents = art.drawing(of: text, typed: typed.count).image }
        }
    }

    private var art: LabelArt {
        LabelArt(isDark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, scale: backingScaleFactor)
    }
}
