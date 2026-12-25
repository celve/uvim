import CoreGraphics
#if canImport(Clickables)
import Clickables
#endif

/// The points to try for a click on a target, whose frame may have changed since its scan.
struct ClickPoints: Equatable {
    /// Two lines of the smallest text a page is likely to have.
    private static let wrappedHeight: CGFloat = 28

    let points: [CGPoint]
    /// Whether the first point stands without asking the app what is there.
    let isCertain: Bool
    /// Whether the target is still where its label was.
    let isInPlace: Bool

    init(on target: Clickable, now frame: CGRect?) {
        let frame = frame ?? target.frame, old = target.frame
        let move = CGVector(dx: frame.minX - old.minX, dy: frame.minY - old.minY)
        isInPlace = abs(move.dx) < 1 && abs(move.dy) < 1 && abs(frame.width - old.width) < 1 && abs(frame.height - old.height) < 1
        let middle = CGPoint(x: target.hitPoint.x + move.dx, y: target.hitPoint.y + move.dy)
        // The middle of a link over two lines can be between them; its last line starts at the left, and its first ends at the right.
        let mayWrap = target.kind == .link && target.inWebContent && frame.height >= Self.wrappedHeight
        isCertain = isInPlace && !mayWrap
        points = [middle] + (mayWrap ? [CGPoint(x: frame.minX + 6, y: frame.maxY - 8), CGPoint(x: frame.maxX - 6, y: frame.minY + 8)] : [])
    }
}
