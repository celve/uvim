import AppKit

/// The sign that navigation has every key, in the bottom left corner of the front window; its look and its place are decided here.
@MainActor
public final class NavigationBadge {
    private let sign = SignView()
    private lazy var panel: ClickThroughPanel = {
        let panel = ClickThroughPanel(frame: CGRect(origin: .zero, size: sign.intrinsicContentSize))
        panel.contentView = sign
        return panel
    }()

    public init() {}

    /// Shows it on `window`, a frame in global screen coordinates with a top-left origin, or moves it there; nil is no window at all.
    public func show(on window: CGRect?) {
        let screens = NSScreen.screens.map(\.frame)
        guard let height = screens.first?.height else { return }
        let place = LabelLayout.signPlace(sign.size, window: window, screens: screens.map { LabelLayout.flipped($0, firstScreenHeight: height) })
        let frame = LabelLayout.flipped(place, firstScreenHeight: height).insetBy(dx: -SignView.edge, dy: -SignView.edge)
        guard !panel.isVisible || panel.frame != frame else { return }
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    public func hide() { panel.orderOut(nil) }
}

private final class SignView: NSView {
    /// The line round it, outside its size.
    static let edge: CGFloat = 1
    private static let left: CGFloat = 9, right: CGFloat = 10
    private let text = NSAttributedString(string: "-- NAV --", attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)])

    var size: CGSize { CGSize(width: text.size().width.rounded(.up) + Self.left + Self.right, height: 20) }
    override var intrinsicContentSize: NSSize { CGRect(origin: .zero, size: size).insetBy(dx: -Self.edge, dy: -Self.edge).size }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        func color(_ light: Int, _ dark: Int) -> NSColor {
            let rgb = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
        let box = bounds.insetBy(dx: Self.edge / 2, dy: Self.edge / 2), shape = NSBezierPath()
        shape.move(to: CGPoint(x: box.maxX, y: box.minY))
        shape.appendArc(from: CGPoint(x: box.maxX, y: box.maxY), to: CGPoint(x: box.minX, y: box.maxY), radius: 6)
        shape.line(to: CGPoint(x: box.minX, y: box.maxY))
        // As the window's own corner.
        shape.appendArc(from: CGPoint(x: box.minX, y: box.minY), to: CGPoint(x: box.maxX, y: box.minY), radius: 10)
        shape.close()
        color(0xE4E4E8, 0x3A3A3F).setFill()
        shape.fill()
        color(0xD9D9DE, 0x414146).setStroke()
        shape.lineWidth = Self.edge
        shape.stroke()
        let words = NSMutableAttributedString(attributedString: text)
        words.addAttribute(.foregroundColor, value: color(0x222226, 0xE9E9EC), range: NSRange(location: 0, length: words.length))
        words.draw(at: CGPoint(x: Self.edge + Self.left, y: (bounds.height - words.size().height) / 2))
    }
}
