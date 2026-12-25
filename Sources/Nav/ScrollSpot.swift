import CoreGraphics
#if canImport(Clickables)
import Clickables
#endif

/// Where a scroll key acts: the innermost area under the pointer, at the pointer, or else the one that shows most.
struct ScrollSpot: Equatable {
    let point: CGPoint
    let height: CGFloat

    /// `pointer` is nil when it is over another app's window.
    init?(among areas: [ScrollArea], in window: CGRect, pointer: CGPoint?) {
        // A page's own frame can be the whole document's.
        let shown = areas.map { (area: $0, frame: window.isNull ? $0.frame : $0.frame.intersection(window)) }
        func size(_ frame: CGRect) -> CGFloat { frame.isNull ? 0 : frame.width * frame.height }
        if let pointer, let under = shown.filter({ $0.frame.contains(pointer) }).min(by: { size($0.frame) < size($1.frame) }) {
            (point, height) = (pointer, under.frame.height)
        } else if let largest = shown.max(by: { size($0.frame) < size($1.frame) }) {
            (point, height) = (largest.area.hitPoint, largest.frame.height)
        } else {
            return nil
        }
    }
}
