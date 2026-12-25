import CoreGraphics
#if canImport(Clickables)
import Clickables
#endif

/// Where a scroll key acts: the innermost area under the pointer, at the pointer, or else the one that shows most.
struct ScrollSpot: Equatable {
    let point: CGPoint
    let height: CGFloat

    /// `pointer` is nil when it is over another app's window.
    init?(among areas: [ScrollArea], pointer: CGPoint?) {
        func size(_ area: ScrollArea) -> CGFloat { area.visible.width * area.visible.height }
        if let pointer, let under = areas.filter({ $0.visible.contains(pointer) }).min(by: { size($0) < size($1) }) {
            (point, height) = (pointer, under.visible.height)
        } else if let largest = areas.max(by: { size($0) < size($1) }) {
            (point, height) = (largest.hitPoint, largest.visible.height)
        } else {
            return nil
        }
    }
}
