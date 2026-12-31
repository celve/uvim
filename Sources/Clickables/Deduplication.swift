import CoreGraphics

enum Deduplication {
    /// Intersection over union above which two targets are one to the eye.
    static let sameFrame: CGFloat = 0.9

    /// Drops what is no longer visible and all but one of the targets in a window that a click cannot tell apart.
    /// Those that give way to another stay in the list and name it.
    static func targets<Node>(among found: [Candidate<Node>]) -> [Candidate<Node>] {
        let bounds = found.map(\.region.bounds)
        let hitPoints = found.map(\.region.hitPoint)
        var kept = found.map(\.isVisible)

        for index in found.indices where kept[index] {
            for other in found.indices[..<index]
                where kept[other] && found[index].front == found[other].front && overlap(bounds[index], bounds[other]) > sameFrame {
                if specificity(found[index].kind) > specificity(found[other].kind) {
                    kept[other] = false
                } else {
                    kept[index] = false
                    break
                }
            }
        }

        for index in found.indices where kept[index] {
            kept[index] = !found.ancestors(of: index, by: \.target).contains { outer in
                kept[outer] && found[index].front == found[outer].front && bounds[outer].insetBy(dx: -1, dy: -1).contains(bounds[index])
                    && sharesAction(found[outer], found[index], covers: bounds[index].contains(hitPoints[outer]))
            }
        }

        // Settled last, so a target gives way only to one that is listed, and changes no other's hit point.
        var listed = separate(found, kept: kept, by: \.target)
        for (index, button) in listed.enumerated() {
            guard let button, button.kind == .button else { continue }
            let outers = found.ancestors(of: index, by: \.target).filter { listed[$0] != nil }
            if button.isMagnifier {
                listed[index]!.winner = outers.first { found[$0].kind == .field && found[$0].visit.depth == button.visit.depth - 1 }
            } else if let top = button.visit.fills, let row = outers.first(where: { found[$0].kind == .row && found[$0].visit.depth >= top }) {
                listed[row]!.winner = index
            }
        }
        let order = listed.indices.filter { listed[$0] != nil }
        let places = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return order.map { index in
            var target = listed[index]!
            target.winner = target.winner.map { places[$0]! }
            return target
        }
    }

    /// Drops what is no longer visible, and a page whose scroll area stays.
    static func scrollers<Node>(among found: [Candidate<Node>]) -> [Candidate<Node>] {
        let visible = found.map(\.isVisible)
        let kept = found.indices.map { index -> Bool in
            guard visible[index], found[index].reading.role == "AXWebArea", let outer = found[index].visit.scroller else { return visible[index] }
            let isParent = found[outer].visit.depth == found[index].visit.depth - 1
            return !(visible[outer] && isParent && found[outer].reading.role == "AXScrollArea")
        }
        return separate(found, kept: kept, by: \.scroller).compactMap { $0 }
    }

    /// The scroll areas and then the sections, each hit where no section or frame inside it is, or as before where that leaves no room.
    static func panes<Node>(_ areas: [Candidate<Node>], _ sections: [Candidate<Node>]) -> [Candidate<Node>] {
        let shown = sections.filter(\.isVisible)
        func extent(_ pane: Candidate<Node>) -> CGRect { pane.visible.reduce(.null) { $0.union($1) } }
        func isInside(_ inner: Candidate<Node>, _ outer: Candidate<Node>) -> Bool {
            extent(outer).insetBy(dx: -1, dy: -1).contains(extent(inner)) && extent(inner).area < extent(outer).area
        }
        return areas.map { area in
            var clear = area
            for section in shown where isInside(section, area) { clear.region.subtract(extent(section)) }
            return clear.region.isTargetable ? clear : area
        } + shown.compactMap { section in
            var clear = section
            for area in areas where isInside(area, section) { clear.region.subtract(extent(area)) }
            return clear.region.isTargetable ? clear : nil
        }
    }

    /// Moves each hit point off what is kept inside its element; nil for one that is not kept or has no room left.
    private static func separate<Node>(
        _ found: [Candidate<Node>], kept: [Bool], by ancestor: KeyPath<Visit<Node>, Int?>
    ) -> [Candidate<Node>?] {
        var separated = found
        for index in found.indices where kept[index] {
            for outer in found.ancestors(of: index, by: ancestor) { separated[outer].region.subtract(found[index].region.bounds) }
        }
        return separated.indices.map { kept[$0] && separated[$0].region.isTargetable ? separated[$0] : nil }
    }

    /// Whether clicking `inner` does what clicking `outer` does; `covers` says that a click on `outer` lands on it.
    private static func sharesAction<Node>(_ outer: Candidate<Node>, _ inner: Candidate<Node>, covers: Bool) -> Bool {
        switch (outer.kind, inner.kind) {
        case (.generic, .generic), (.field, .generic), (.row, .button), (.row, .link), (.generic, .button), (.generic, .link): covers
        case (_, .generic), (.row, .row), (.button, .button), (.button, .link), (.link, .button), (.link, .link): true
        // A click on a native cell's text selects its row.
        case (.row, .field): !inner.visit.inWebContent
        default: false
        }
    }

    private static func specificity(_ kind: Clickable.Kind) -> Int {
        switch kind {
        case .generic: 0
        case .row: 1
        default: 2
        }
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let shared = a.intersection(b).area
        return shared == 0 ? 0 : shared / (a.area + b.area - shared)
    }
}

private extension Array {
    func ancestors<Node>(of index: Int, by ancestor: KeyPath<Visit<Node>, Int?>) -> [Int] where Element == Candidate<Node> {
        self[index].visit[keyPath: ancestor].map { [$0] + ancestors(of: $0, by: ancestor) } ?? []
    }
}
