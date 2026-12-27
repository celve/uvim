import AppKit

/// One screen's labels, a layer each: a view drawn as a whole would cost the screen's every pixel.
final class LabelPanel: NSPanel {
    private var shown: [(text: String, target: CGRect, layer: CALayer)] = []
    /// The labels with their mark, and under them the outline of a target just clicked.
    private let board = CALayer(), outlines = CALayer()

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
        contentView?.layer?.sublayers = [outlines, board]
    }

    /// `screen` is this panel's frame in the labels' coordinates. Labels that were not up yet fade in if it `moves`.
    func show(_ labels: [OverlayLabel], isPartial: Bool, on screen: CGRect, moves: Bool) {
        let old = Set(shown.map(\.text))
        board.sublayers = nil
        shown = []
        guard !labels.isEmpty else { return orderOutIfEmpty() }
        let scale = backingScaleFactor, sheet = art.sheet(of: labels.map(\.text) + (isPartial ? ["partial"] : []))
        var places = LabelLayout.places(for: zip(labels, sheet.cells).map { ($0.target, $1.size) }, on: screen)
        if isPartial, let mark = sheet.cells.last {
            places.append(LabelLayout.markPlace(mark.size, targets: labels.map(\.target), on: screen, avoiding: places))
        }
        for (index, cell) in sheet.cells.enumerated() {
            let layer = CALayer()
            layer.show(cell, of: sheet.image, scale: scale)
            layer.frame = place(places[index], on: screen)
            board.addSublayer(layer)
            if moves, index < labels.count ? !old.contains(labels[index].text) : old.isEmpty {
                layer.fade(from: LabelMotion.start, to: 1, over: LabelMotion.appearing)
            }
            if index < labels.count {
                shown.append((labels[index].text, labels[index].target, layer))
            } else {
                // The mark is under the labels, so that on a screen with no room left it still hides no key.
                layer.zPosition = -1
            }
        }
        orderFrontRegardless()
    }

    func narrow(to typed: String, moves: Bool) {
        let left = shown.filter { $0.text.hasPrefix(typed) }
        for (text, _, layer) in shown where text.hasPrefix(typed) != (layer.opacity == 1) {
            layer.opacity == 1 ? layer.leave(moves: moves) : layer.fade(from: moves ? LabelMotion.start : nil, to: 1, over: LabelMotion.appearing)
        }
        let sheet = art.sheet(of: left.map(\.text), typed: typed.count)
        for (label, cell) in zip(left, sheet.cells) {
            label.layer.show(cell, of: sheet.image, scale: backingScaleFactor)
        }
    }

    /// Puts the labels away with a fade, the one on `chosen` at once.
    func putAway(choosing chosen: CGRect?) {
        for layer in board.sublayers ?? [] where layer.opacity == 1 {
            layer.leave(moves: !shown.contains { $0.layer === layer && $0.target == chosen })
        }
        shown = []
        remove(board.sublayers ?? [], after: LabelMotion.leaving)
    }

    /// Outlines a target for a moment.
    func flash(_ target: CGRect, on screen: CGRect) {
        let ring = place(target, on: screen).insetBy(dx: -1, dy: -1), radius = min(5, ring.width / 2, ring.height / 2)
        let edge = CAShapeLayer(), line = CAShapeLayer()
        for layer in [edge, line] {
            layer.path = CGPath(roundedRect: ring, cornerWidth: radius, cornerHeight: radius, transform: nil)
            layer.fillColor = nil
            layer.contentsScale = backingScaleFactor
        }
        (edge.lineWidth, edge.strokeColor) = (4, NSColor(white: 0, alpha: 0.45).cgColor)
        (line.lineWidth, line.strokeColor) = (2, LabelArt.yellow.cgColor)
        edge.addSublayer(line)
        outlines.sublayers = [edge]
        edge.fade(from: 1, to: 0, over: LabelMotion.flashing, curve: CAMediaTimingFunction(controlPoints: 0.4, 0, 1, 1))
        orderFrontRegardless()
        remove([edge], after: LabelMotion.flashing)
    }

    func dropFlash() {
        outlines.sublayers = nil
        orderOutIfEmpty()
    }

    /// Takes away layers that have faded, and the panel with the last of them; what came up meanwhile stays.
    private func remove(_ layers: [CALayer], after seconds: Double) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            layers.forEach { $0.removeFromSuperlayer() }
            self?.orderOutIfEmpty()
        }
    }

    private func orderOutIfEmpty() {
        if [board, outlines].allSatisfy({ $0.sublayers?.isEmpty ?? true }) { orderOut(nil) }
    }

    /// From the labels' coordinates to the panel's own.
    private func place(_ rect: CGRect, on screen: CGRect) -> CGRect {
        LabelLayout.flipped(rect.offsetBy(dx: -screen.minX, dy: -screen.minY), firstScreenHeight: screen.height)
    }

    private var art: LabelArt {
        LabelArt(isDark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, scale: backingScaleFactor)
    }
}

private extension CALayer {
    /// Holds its last opacity from the start, so that nothing it still draws outlasts the fade, however busy uvim is. With no start it is a cut.
    func fade(from start: Float?, to end: Float, over seconds: Double, curve: CAMediaTimingFunction = CAMediaTimingFunction(name: .linear)) {
        opacity = end
        removeAnimation(forKey: "fade")
        guard let start else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration, fade.timingFunction) = (start, end, seconds, curve)
        // The window server can draw a frame before the fade begins, which would show its end.
        fade.fillMode = .backwards
        add(fade, forKey: "fade")
    }

    /// From the opacity it has reached, since it may still be fading in.
    func leave(moves: Bool) {
        fade(from: moves ? presentation()?.opacity ?? opacity : nil, to: 0, over: LabelMotion.leaving)
    }
}
