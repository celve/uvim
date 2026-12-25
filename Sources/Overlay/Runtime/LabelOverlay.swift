import AppKit

/// Labels over every app's windows, which take no click, key or focus from any of them.
@MainActor
public final class LabelOverlay {
    private let screens: () -> [NSRect]
    private var panels: [LabelPanel] = []
    private var labels: [OverlayLabel] = []
    private var isPartial = false
    private var typed = ""
    private var observer: NSObjectProtocol?

    /// Makes its panels now, so that the first labels do not wait for them.
    public convenience init() {
        self.init(screens: { NSScreen.screens.map(\.frame) })
    }

    /// `screens` gives AppKit's frames, the one with the menu bar first.
    init(screens: @escaping () -> [NSRect]) {
        self.screens = screens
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
        update(draw)
    }

    /// Keeps the labels that start with `typed`, which they show apart from the rest; an empty one brings all back.
    public func narrow(to typed: String) {
        self.typed = typed
        update { for panel in panels { panel.narrow(to: typed) } }
    }

    public func hide() {
        show([])
    }

    private func makePanels() {
        panels.forEach { $0.close() }
        panels = screens().map(LabelPanel.init)
    }

    private func screensChanged() {
        makePanels()
        update(draw)
    }

    private func draw() {
        guard let height = panels.first?.frame.height else { return }
        let frames = panels.map { LabelLayout.flipped($0.frame, firstScreenHeight: height) }
        let shown = Dictionary(grouping: labels) { LabelLayout.screen(showing: $0.target, in: frames) }
        for (index, panel) in panels.enumerated() {
            panel.show(shown[index] ?? [], isPartial: isPartial, on: frames[index])
            if !typed.isEmpty { panel.narrow(to: typed) }
        }
    }

    /// Draws with no fade, and now rather than at the end of the run loop's turn, which the caller may go on using.
    private func update(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
        CATransaction.flush()
    }
}
