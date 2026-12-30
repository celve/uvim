import CoreGraphics
#if canImport(Clickables)
import Clickables
#endif

/// Where a scroll key acts: the innermost area under the pointer, at the pointer, or else the one that shows most.
struct ScrollSpot: Equatable {
    let point: CGPoint
    let height: CGFloat

    /// `reaches` says whether a scroll at a point goes to the area's own window.
    init?(among areas: [ScrollArea], pointer: CGPoint?, chosen: ScrollArea? = nil, reaches: (ScrollArea, CGPoint) -> Bool = { _, _ in true }) {
        if let chosen {
            guard reaches(chosen, chosen.hitPoint) else { return nil }
            point = chosen.hitPoint
            height = chosen.extent.height
            return
        }
        func size(_ area: ScrollArea) -> CGFloat { area.visible.reduce(0) { $0 + $1.width * $1.height } }
        let under = pointer.flatMap { pointer in
            areas.filter { $0.visible.contains { $0.contains(pointer) } && reaches($0, pointer) }.min { size($0) < size($1) }
        }
        guard let area = under ?? areas.sorted(by: { size($0) > size($1) }).first(where: { reaches($0, $0.hitPoint) }) else { return nil }
        point = under == nil ? area.hitPoint : pointer ?? area.hitPoint
        height = area.extent.height
    }
}

extension ScrollArea {
    var extent: CGRect { visible.reduce(.null) { $0.union($1) } }

    // The scanner keeps the hit point clear of nested panes, even where their corners coincide.
    var label: CGRect { CGRect(x: hitPoint.x - 1, y: hitPoint.y - 1, width: 2, height: 2) }
}
