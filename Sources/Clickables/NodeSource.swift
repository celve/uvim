import CoreGraphics

/// One element's batched read.
public struct Reading<Node> {
    public var role: String?
    public var subrole: String?
    public var title: String?
    public var frame: CGRect?
    /// Nil when the element does not say, which counts as enabled.
    public var enabled: Bool?
    /// Whether Chromium drew it, in a page or in the window around one.
    public var isChromium: Bool
    public var children: [Node]

    public init(
        role: String?, subrole: String? = nil, title: String? = nil, frame: CGRect? = nil, enabled: Bool? = nil, isChromium: Bool = false,
        children: [Node] = []
    ) {
        self.role = role
        self.subrole = subrole
        self.title = title
        self.frame = frame
        self.enabled = enabled
        self.isChromium = isChromium
        self.children = children
    }
}

/// Where a walk reads its elements: live AX or a fixture. Nodes that are the same element must be equal.
public struct NodeSource<Node: Hashable> {
    let read: (Node) -> Reading<Node>
    let actions: (Node) -> [String]
    let isFocusable: (Node) -> Bool

    /// `actions` and `isFocusable` cost a call each, so the walk makes them only for a visible element its role leaves open.
    public init(
        read: @escaping (Node) -> Reading<Node>, actions: @escaping (Node) -> [String], isFocusable: @escaping (Node) -> Bool
    ) {
        self.read = read
        self.actions = actions
        self.isFocusable = isFocusable
    }

    /// This source with a Chromium page holding only what a search of it finds, nested as the page nests it, so every rule applies unchanged.
    /// `search` lists the links, controls and frames a page shows, in tree order, with its images, headings and tables when asked for `all`.
    /// `count` says how many of those are in one of them, itself included. The page is walked when either goes unanswered, or they disagree.
    func searchingPages(_ search: @escaping (Node, _ all: Bool) -> [Node]?, count: @escaping (Node, _ all: Bool) -> Int?) -> NodeSource {
        /// Whether a link or button shows that the page lists no presses, without which the others are no targets.
        func hidesPresses(_ results: [Node]) -> Bool {
            var isShown = false
            for result in results {
                let listed = actions(result)
                if listed.contains("AXPress") { return false }
                if isShown || listed.isEmpty { continue }
                let reading = read(result)
                isShown = ["AXLink", "AXButton"].contains(reading.role) && reading.enabled != false
            }
            return isShown
        }
        /// What the page and each result hold of the results.
        func nested(_ results: [Node], in page: Node, all: Bool) -> [Node: [Node]]? {
            var children: [Node: [Node]] = [page: []]
            // The page and the results around the next one, innermost last, with how many are still to come in each.
            var around = [(node: page, left: results.count)]
            for result in results {
                while around[around.count - 1].left == 0 { around.removeLast() }
                let parent = around.count - 1
                guard let size = count(result, all), 1...around[parent].left ~= size else { return nil }
                children[around[parent].node]!.append(result)
                children[result] = []
                around[parent].left -= size
                around.append((result, size - 1))
            }
            return children
        }
        func searched(_ page: Node) -> [Node: [Node]]? {
            guard let results = search(page, false) else { return nil }
            if hidesPresses(results) { return nested(results, in: page, all: false) }
            return search(page, true).flatMap { nested($0, in: page, all: true) }
        }
        var found: [Node: [Node]] = [:]
        return NodeSource(
            read: { node in
                var reading = read(node)
                if found[node] == nil, reading.role == "AXWebArea", reading.isChromium, let page = searched(node) {
                    found.merge(page) { $1 }
                }
                // No search finds a table's rows and cells, or a list box's options.
                if !["AXTable", "AXList"].contains(reading.role) { reading.children = found[node] ?? reading.children }
                return reading
            },
            actions: actions, isFocusable: isFocusable
        )
    }
}
