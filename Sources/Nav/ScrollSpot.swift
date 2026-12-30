import CoreGraphics
#if canImport(Clickables)
import Clickables
#endif

/// Where a scroll key acts: the innermost area under the pointer, at the pointer, or else the one that shows most.
struct ScrollSpot: Equatable {
    let point: CGPoint
    let height: CGFloat

    /// `reaches` says whether a scroll at a point goes to the area's own window.
    init?(among areas: [ScrollArea], pointer: CGPoint?, chosen: ScrollArea? = nil, avoiding covers: [CGRect] = [],
          reaches: (ScrollArea, CGPoint) -> Bool = { _, _ in true }) {
        if let chosen {
            guard let target = chosen.point(avoiding: covers), reaches(chosen, target) else { return nil }
            point = target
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
    func point(avoiding covers: [CGRect]) -> CGPoint? {
        guard !covers.isEmpty else { return hitPoint }
        // Prefer a column that stays clear as frames scroll up or down between key repeats.
        let bounds = extent
        let columns = covers.map { CGRect(x: $0.minX, y: bounds.minY, width: $0.width, height: bounds.height) }
        return middle(outside: columns) ?? middle(outside: covers)
    }

    private func middle(outside covers: [CGRect]) -> CGPoint? {
        var pieces = visible
        for cover in covers {
            pieces = pieces.flatMap { piece -> [CGRect] in
                let hole = piece.intersection(cover)
                if hole.isEmpty { return [piece] }
                let (top, rest) = piece.divided(atDistance: hole.minY - piece.minY, from: .minYEdge)
                let (row, bottom) = rest.divided(atDistance: hole.height, from: .minYEdge)
                let left = row.divided(atDistance: hole.minX - row.minX, from: .minXEdge).slice
                let right = row.divided(atDistance: row.maxX - hole.maxX, from: .maxXEdge).slice
                return [top, bottom, left, right].filter { min($0.width, $0.height) >= 4 }
            }
        }
        guard let best = pieces.max(by: { $0.width * $0.height < $1.width * $1.height }) else { return nil }
        return CGPoint(x: best.midX, y: best.midY)
    }

    var extent: CGRect { visible.reduce(.null) { $0.union($1) } }

    // The scanner keeps the hit point clear of nested panes, even where their corners coincide.
    var label: CGRect { CGRect(x: hitPoint.x - 1, y: hitPoint.y - 1, width: 2, height: 2) }
}
