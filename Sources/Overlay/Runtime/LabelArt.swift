import AppKit

/// How labels look: dark on yellow, or yellow on dark in Dark Mode, with an edge that shows on content of either kind.
struct LabelArt {
    let isDark: Bool
    let scale: CGFloat

    private static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)
    private static let yellow = NSColor(srgbRed: 1, green: 0.86, blue: 0.35, alpha: 1)
    private static let ink = NSColor(srgbRed: 0.13, green: 0.13, blue: 0.15, alpha: 1)

    /// All the labels in one image, which reaches the screen far sooner than one each, and the part of it each takes, in points.
    /// The first `typed` characters are dimmed.
    func sheet(of texts: [String], typed: Int = 0) -> (image: CGImage?, cells: [CGRect]) {
        let color = isDark ? Self.yellow : Self.ink
        let lines = texts.map { text in
            let string = NSMutableAttributedString(string: text, attributes: [.font: Self.font, .foregroundColor: color])
            string.addAttribute(.foregroundColor, value: color.withAlphaComponent(0.4), range: NSRange(text.prefix(typed).startIndex..<text.prefix(typed).endIndex, in: text))
            return CTLineCreateWithAttributedString(string)
        }
        let height: CGFloat = 16
        var cells: [CGRect] = []
        for line in lines {
            let width = CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up) + 2 * LabelLayout.margin.width
            let last = cells.last ?? .zero, fits = last.maxX + width <= 1024
            cells.append(CGRect(x: fits ? last.maxX : 0, y: fits ? last.minY : last.maxY, width: width, height: height))
        }
        guard let top = cells.last?.maxY, let right = cells.map(\.maxX).max(), let context = CGContext(
            data: nil, width: Int(right * scale), height: Int(top * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (nil, cells) }
        context.scaleBy(x: scale, y: scale)
        for cell in cells {
            context.addPath(CGPath(roundedRect: cell.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 4, cornerHeight: 4, transform: nil))
        }
        context.setFillColor((isDark ? Self.ink : Self.yellow).cgColor)
        context.setStrokeColor(NSColor(white: isDark ? 1 : 0, alpha: 0.45).cgColor)
        context.drawPath(using: .fillStroke)
        for (line, cell) in zip(lines, cells) {
            context.textPosition = CGPoint(x: cell.minX + LabelLayout.margin.width, y: cell.minY + 4)
            CTLineDraw(line, context)
        }
        return (context.makeImage(), cells)
    }
}

extension LabelArt {
    @MainActor init(for panel: NSPanel, scale: CGFloat) {
        self.init(isDark: panel.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, scale: scale)
    }
}

extension CALayer {
    /// Shows one cell of a sheet.
    func show(_ cell: CGRect, of image: CGImage?, scale: CGFloat) {
        guard let image else { return }
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        contents = image
        contentsRect = CGRect(x: cell.minX / size.width, y: cell.minY / size.height, width: cell.width / size.width, height: cell.height / size.height)
    }
}
