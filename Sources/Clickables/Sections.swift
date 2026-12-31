import CoreGraphics

/// The parts of pages that may scroll without being a frame, which no attribute tells: lists, trees, tables, code areas and groups
/// that take the focus, the outer one of two.
struct Sections<Node: Hashable> {
    private(set) var found: [Candidate<Node>] = []
    private let source: NodeSource<Node>
    private let pages: [Candidate<Node>]
    private let expired: () -> Bool
    private var known: [Node: Reading<Node>] = [:]

    /// `seen` is what the walk read in the pages among `areas`, and `kept` a section to list for as long as it shows, whatever it is now.
    init(
        in areas: [Candidate<Node>], seen: [(place: Int, visit: Visit<Node>, reading: Reading<Node>)], keeping kept: Node?,
        source: NodeSource<Node>, expired: @escaping () -> Bool
    ) {
        self.source = source
        self.expired = expired
        pages = areas.filter { $0.reading.role == "AXWebArea" }
        for (_, visit, reading) in seen { known[visit.node] = reading }

        if let kept, !areas.contains(where: { $0.visit.node == kept }), let reading = read(kept) { add(kept, reading, isKept: true) }
        // A search of a page finds what its frames show too.
        for list in pages.filter({ $0.reading.isChromium && !$0.visit.inWebContent }).flatMap({ source.lists($0.visit.node) }) {
            if let reading = read(list) { add(list, reading) }
        }
        // The places of what is in a section, parents first: WebKit gives a list the frame of all it holds, larger than the pane it scrolls in.
        var within: Set<Int> = []
        for (place, visit, reading) in seen where !expired() && !isInside(reading) {
            if within.contains(visit.parent) { within.insert(place); continue }
            switch reading.role {
            case "AXList", "AXOutline", "AXTable", "AXGrid": add(visit.node, reading)
            case "AXRow" where reading.subrole == "AXOutlineRow": climb(from: visit.node) { $0.role == "AXOutline" }
            case "AXTextField", "AXTextArea": climb(from: visit.node) { $0.subrole == "AXCodeStyleGroup" }
            case "AXGroup":
                if reading.isChromium || visit.parentRole == "AXList", let list = outer(visit.node), list.reading.role == "AXList" {
                    // A row, never listed itself. Slack draws its message list as nothing, and only the rows, which lie outside it, show.
                    if !isLarge(list.reading.frame), let row = reading.frame, let frame = list.reading.frame,
                       row.width > frame.width, row.height > frame.height {
                        climb(from: list.node, to: { isLarge($0.frame) })
                    }
                } else if reading.subrole == "AXCodeStyleGroup" || isLarge(reading.frame) && source.isFocusable(visit.node) {
                    add(visit.node, reading)
                }
            default: break
            }
            if found.contains(where: { $0.visit.node == visit.node }) { within.insert(place) }
        }
        found.sort { $0.shown.area > $1.shown.area }
        found = found.enumerated().filter { index, section in
            section.visit.node == kept || !found[..<index].contains { holds($0.shown, section.shown) }
        }.map(\.element).sorted { ($0.shown.minX, $0.shown.minY) < ($1.shown.minX, $1.shown.minY) }
    }

    private mutating func add(_ node: Node, _ reading: Reading<Node>, isKept: Bool = false) {
        // The page that shows most of it, and of a page and its frame the frame.
        func room(_ page: Candidate<Node>) -> (CGFloat, CGFloat) { (page.shown.intersection(reading.frame ?? .null).area, -page.shown.area) }
        guard let frame = reading.frame, let page = pages.max(by: { room($0) < room($1) }), !found.contains(where: { $0.visit.node == node }) else { return }
        var visit = page.visit
        (visit.node, visit.clip, visit.inWebContent) = (node, page.shown, true)
        var section = Candidate(visit: visit, reading: reading, frame: frame, region: Region(.null, within: []))
        section.front = page.front
        if isKept || isLarge(section.shown) && section.shown.width < page.shown.width * 0.95 { found.append(section) }
    }

    private mutating func climb(from node: Node, to isWanted: (Reading<Node>) -> Bool) {
        var node = node
        while let next = outer(node), next.reading.role != "AXWebArea" {
            if isWanted(next.reading) { return add(next.node, next.reading) }
            node = next.node
        }
    }

    private mutating func outer(_ node: Node) -> (node: Node, reading: Reading<Node>)? {
        guard !expired(), let parent = source.parent(node), let reading = read(parent) else { return nil }
        return (parent, reading)
    }

    private mutating func read(_ node: Node) -> Reading<Node>? {
        if known[node] == nil, !expired() { known[node] = source.read(node) }
        return known[node]
    }

    /// Whether it would give way to a section already found.
    private func isInside(_ reading: Reading<Node>) -> Bool {
        guard let frame = reading.frame, !frame.isEmpty else { return false }
        return found.contains { holds($0.shown, frame) }
    }
}

private func isLarge(_ frame: CGRect?) -> Bool { frame.map { $0.width >= 120 && $0.height >= 90 } ?? false }

private func holds(_ outer: CGRect, _ inner: CGRect) -> Bool { outer.insetBy(dx: -1, dy: -1).contains(inner) }

private extension Candidate {
    var shown: CGRect { frame.intersection(visit.clip) }
}
