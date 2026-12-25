import CoreGraphics

enum Deduplication {
    /// Intersection over union above which two targets are one to the eye.
    static let sameFrame: CGFloat = 0.9

    /// Drops what is no longer visible and all but one of the targets in a window that a click cannot tell apart.
    static func targets<Node>(among all: [Candidate<Node>]) -> [Candidate<Node>] {
        var found = all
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

        // Only now is what is left of each target known, so none gives way to one that goes.
        func yield(_ index: Int, to other: Int) {
            kept[index] = false
            found[other].standIn = [found[index]]
        }
        for index in found.indices where kept[index] && found[index].kind == .button {
            let depth = found[index].visit.depth
            let outers = found.ancestors(of: index, by: \.target).filter { kept[$0] }
            if found[index].isMagnifier {
                if let field = outers.first(where: { found[$0].kind == .field && found[$0].visit.depth == depth - 1 }) { yield(index, to: field) }
            } else if let top = found[index].visit.fills, let row = outers.first(where: { found[$0].kind == .row && found[$0].visit.depth >= top }),
                      !found.indices.contains(where: { kept[$0] && found.ancestors(of: $0, by: \.target).contains(index) }) {
                yield(row, to: index)
            }
        }
        return separate(found, kept: kept, by: \.target)
    }

    /// Drops what is no longer visible, and a page whose scroll area stays.
    static func scrollers<Node>(among found: [Candidate<Node>]) -> [Candidate<Node>] {
        let visible = found.map(\.isVisible)
        let kept = found.indices.map { index -> Bool in
            guard visible[index], found[index].reading.role == "AXWebArea", let outer = found[index].visit.scroller else { return visible[index] }
            let isParent = found[outer].visit.depth == found[index].visit.depth - 1
            return !(visible[outer] && isParent && found[outer].reading.role == "AXScrollArea")
        }
        return separate(found, kept: kept, by: \.scroller)
    }

    /// Moves each hit point off what is kept inside its element, and drops an element with no room left.
    private static func separate<Node>(
        _ found: [Candidate<Node>], kept: [Bool], by ancestor: KeyPath<Visit<Node>, Int?>
    ) -> [Candidate<Node>] {
        var separated = found
        for index in found.indices where kept[index] {
            for outer in found.ancestors(of: index, by: ancestor) { separated[outer].region.subtract(found[index].region.bounds) }
        }
        return separated.indices.filter { kept[$0] && separated[$0].region.isTargetable }.map { separated[$0] }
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
