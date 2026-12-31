import CoreGraphics

/// What is left of a rectangle after clips and covers, as rectangles that do not overlap.
struct Region {
    static let minimumSide: CGFloat = 4

    private(set) var pieces: [CGRect]

    init(_ rect: CGRect, within screens: [CGRect]) {
        pieces = screens.map { $0.intersection(rect) }.filter { !$0.isEmpty }
    }

    var area: CGFloat { pieces.reduce(0) { $0 + $1.area } }
    var bounds: CGRect { pieces.reduce(.null) { $0.union($1) } }
    var isTargetable: Bool { pieces.contains { min($0.width, $0.height) >= Self.minimumSide } }

    /// The middle of what is visible, or of its largest piece when something covers the middle.
    var hitPoint: CGPoint {
        let middle = bounds.middle
        if pieces.contains(where: { $0.contains(middle) }) { return middle }
        return pieces.max { $0.area < $1.area }?.middle ?? middle
    }

    mutating func keep(_ part: CGRect) { pieces = pieces.map { $0.intersection(part) }.filter { !$0.isEmpty } }

    mutating func subtract(_ cover: CGRect) {
        pieces = pieces.flatMap { piece -> [CGRect] in
            let hole = piece.intersection(cover)
            if hole.isEmpty { return [piece] }
            return [
                CGRect(x: piece.minX, y: piece.minY, width: piece.width, height: hole.minY - piece.minY),
                CGRect(x: piece.minX, y: hole.maxY, width: piece.width, height: piece.maxY - hole.maxY),
                CGRect(x: piece.minX, y: hole.minY, width: hole.minX - piece.minX, height: hole.height),
                CGRect(x: hole.maxX, y: hole.minY, width: piece.maxX - hole.maxX, height: hole.height),
            ].filter { !$0.isEmpty }
        }
    }
}

extension CGRect {
    var area: CGFloat { isEmpty ? 0 : width * height }
    var middle: CGPoint { CGPoint(x: midX, y: midY) }
}
