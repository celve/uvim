import AppKit

/// Labels over every app's windows, which take no click, key or focus from any of them.
@MainActor
public final class LabelOverlay {
    private let screens: () -> [NSRect]
    private let reducesMotion: () -> Bool
    private var panels: [LabelPanel] = []
    private var labels: [OverlayLabel] = []
    private var isPartial = false
    private var typed = ""
    /// Whether the labels now up, or last up, come and go with a fade.
    private var moves = false
    /// Whether the last labels went away for a click that may still be marked.
    private var canFlash = false
    private var observer: NSObjectProtocol?

    /// Makes its panels now, so that the first labels do not wait for them.
    public convenience init() {
        self.init(screens: { NSScreen.screens.map(\.frame) }, reducesMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
    }

    /// `screens` gives AppKit's frames, the one with the menu bar first.
    init(screens: @escaping () -> [NSRect], reducesMotion: @escaping () -> Bool) {
        self.screens = screens
        self.reducesMotion = reducesMotion
        makePanels()
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    deinit {
        observer.map(NotificationCenter.default.removeObserver)
    }

    /// Replaces what is shown, narrowed to `typed` from the start. `isPartial` adds a mark saying that targets may be missing.
    /// With no labels nothing is shown.
    public func show(_ labels: [OverlayLabel], typed: String = "", isPartial: Bool = false) {
        self.labels = labels
        self.isPartial = isPartial
        self.typed = typed
        canFlash = false
        if !labels.isEmpty { moves = LabelMotion.moves(count: labels.count, reducesMotion: reducesMotion()) }
        update {
            if !labels.isEmpty { panels.forEach { $0.dropFlash() } }
            draw(moves: moves)
        }
    }

    /// Keeps the labels that start with `typed`, which they show apart from the rest; an empty one brings all back.
    public func narrow(to typed: String) {
        self.typed = typed
        update { for panel in panels { panel.narrow(to: typed, moves: moves) } }
    }

    /// Puts the labels away as the user asked, with a fade; the label on `chosen` goes at once.
    public func hide(choosing chosen: CGRect? = nil) {
        guard moves else { return show([]) }
        labels = []
        canFlash = chosen != nil
        update { for panel in panels { panel.putAway(choosing: chosen) } }
    }

    /// Outlines the target that was clicked, for a moment, unless other labels came up since it was chosen.
    public func flash(_ target: CGRect, standalone: Bool = false) {
        let frames = frames
        guard standalone ? !reducesMotion() : canFlash, let index = LabelLayout.screen(showing: target, in: frames) else { return }
        update { panels[index].flash(target, on: frames[index]) }
    }

    /// Takes all of it off the screen at once, fades under way too, for what is under it has changed.
    public func drop(keepsFlash: Bool = false) {
        guard panels.contains(where: \.isVisible) else { return }
        show([])
        if !keepsFlash { panels.forEach { $0.dropFlash() } }
    }

    private func makePanels() {
        panels.forEach { $0.close() }
        panels = screens().map(LabelPanel.init)
    }

    private func screensChanged() {
        makePanels()
        update { draw(moves: false) }
    }

    /// The panels' frames in the labels' coordinates.
    private var frames: [CGRect] {
        panels.map { LabelLayout.flipped($0.frame, firstScreenHeight: panels[0].frame.height) }
    }

    private func draw(moves: Bool) {
        let frames = frames
        let shown = Dictionary(grouping: labels) { LabelLayout.screen(showing: $0.target, in: frames) }
        for (index, panel) in panels.enumerated() {
            panel.show(shown[index] ?? [], isPartial: isPartial, on: frames[index], moves: moves)
            if !typed.isEmpty { panel.narrow(to: typed, moves: false) }
        }
    }

    /// Draws with no fade but those asked for, and now rather than at the end of the run loop's turn, which the caller may go on using.
    private func update(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
        CATransaction.flush()
    }
}
