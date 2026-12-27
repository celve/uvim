import AppKit

/// The sign that navigation has every key, up for as long as it has them; its look and its place are decided here alone.
@MainActor
public final class NavigationBadge {
    private var panel: ClickThroughPanel?

    public init() {}

    /// At the bottom of the screen whose window has the keys, above the Dock.
    public func show() {
        guard let screen = NSScreen.main else { return }
        let panel = panel ?? ClickThroughPanel(frame: .zero)
        self.panel = panel
        let sheet = LabelArt(for: panel, scale: screen.backingScaleFactor).sheet(of: ["NAV"])
        guard let size = sheet.cells.first?.size else { return }
        panel.setFrame(CGRect(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.minY + 12, width: size.width, height: size.height), display: false)
        panel.contentView?.layer?.show(CGRect(origin: .zero, size: size), of: sheet.image, scale: screen.backingScaleFactor)
        panel.orderFrontRegardless()
    }

    public func hide() { panel?.orderOut(nil) }
}
