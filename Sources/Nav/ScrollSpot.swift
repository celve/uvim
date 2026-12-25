import CoreGraphics
#if canImport(Clickables)
import Clickables
#endif

/// Where a scroll key acts: the innermost area under the pointer, at the pointer, or else the one that shows most.
struct ScrollSpot: Equatable {
    let area: ClickableID
    let point: CGPoint
    let height: CGFloat

    /// `pointer` is nil when it is over another app's window.
    init?(among areas: [ScrollArea], pointer: CGPoint?) {
        func size(_ area: ScrollArea) -> CGFloat { area.visible.reduce(0) { $0 + $1.width * $1.height } }
        let under = pointer.flatMap { pointer in
            areas.filter { $0.visible.contains { $0.contains(pointer) } }.min { size($0) < size($1) }
        }
        guard let area = under ?? areas.max(by: { size($0) < size($1) }) else { return nil }
        self.area = area.id
        point = under == nil ? area.hitPoint : pointer ?? area.hitPoint
        height = area.visible.reduce(CGRect.null) { $0.union($1) }.height
    }
}
