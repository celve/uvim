import AppKit

/// How a label looks: dark on yellow, or yellow on dark in Dark Mode, with an edge that shows on content of either kind.
struct LabelArt {
    let isDark: Bool
    let scale: CGFloat

    private static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)
    private static let yellow = NSColor(srgbRed: 1, green: 0.86, blue: 0.35, alpha: 1)
    private static let ink = NSColor(srgbRed: 0.13, green: 0.13, blue: 0.15, alpha: 1)

    /// The first `typed` characters are dimmed.
    func drawing(of text: String, typed: Int = 0) -> (size: CGSize, image: CGImage?) {
        let color = isDark ? Self.yellow : Self.ink
        let string = NSMutableAttributedString(string: text, attributes: [.font: Self.font, .foregroundColor: color])
        let dimmed = NSRange(text.startIndex..<text.index(text.startIndex, offsetBy: min(typed, text.count)), in: text)
        string.addAttribute(.foregroundColor, value: color.withAlphaComponent(0.4), range: dimmed)
        let line = CTLineCreateWithAttributedString(string)
        let size = CGSize(width: CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up) + 8, height: 16)

        guard let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (size, nil) }
        context.scaleBy(x: scale, y: scale)
        context.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), cornerWidth: 4, cornerHeight: 4, transform: nil))
        context.setFillColor((isDark ? Self.ink : Self.yellow).cgColor)
        context.setStrokeColor(NSColor(white: isDark ? 1 : 0, alpha: 0.45).cgColor)
        context.drawPath(using: .fillStroke)
        context.textPosition = CGPoint(x: 4, y: 4)
        CTLineDraw(line, context)
        return (size, context.makeImage())
    }
}
