import CoreGraphics
#if canImport(Clickables)
import Clickables
#endif

/// Where a scroll key acts: the innermost area under the pointer, at the pointer, or else the one that shows most.
struct ScrollSpot: Equatable {
    let point: CGPoint
    let height: CGFloat

    /// `reaches` says whether a scroll at a point goes to the area's own window.
    init?(among areas: [ScrollArea], pointer: CGPoint?, reaches: (ScrollArea, CGPoint) -> Bool = { _, _ in true }) {
        func size(_ area: ScrollArea) -> CGFloat { area.visible.reduce(0) { $0 + $1.width * $1.height } }
        let under = pointer.flatMap { pointer in
            areas.filter { $0.visible.contains { $0.contains(pointer) } && reaches($0, pointer) }.min { size($0) < size($1) }
        }
        guard let area = under ?? areas.sorted(by: { size($0) > size($1) }).first(where: { reaches($0, $0.hitPoint) }) else { return nil }
        point = under == nil ? area.hitPoint : pointer ?? area.hitPoint
        height = area.visible.reduce(CGRect.null) { $0.union($1) }.height
    }
}
