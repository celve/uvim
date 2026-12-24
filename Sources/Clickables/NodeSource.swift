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
    /// `search` lists the links, controls and frames a page shows, in tree order, and `count` how many of them are in one of them, itself included.
    /// The page is walked when they go unanswered or disagree, and unless a link or button shows that it lists no presses, on these or on the rest.
    func searchingPages(_ search: @escaping (Node) -> [Node]?, count: @escaping (Node) -> Int?) -> NodeSource {
        /// What the page and each result hold of the results; nil to walk the page.
        func nested(in page: Node) -> [Node: [Node]]? {
            guard let results = search(page) else { return nil }
            var children: [Node: [Node]] = [page: []]
            var hidesPresses = false
            // The page and the results around the next one, innermost last, with how many are still to come in each.
            var around = [(node: page, left: results.count)]
            for result in results {
                while around[around.count - 1].left == 0 { around.removeLast() }
                let parent = around.count - 1, listed = actions(result)
                guard !listed.contains("AXPress"), let size = count(result), 1...around[parent].left ~= size else { return nil }
                if !hidesPresses, !listed.isEmpty {
                    let reading = read(result)
                    hidesPresses = ["AXLink", "AXButton"].contains(reading.role) && reading.enabled != false
                }
                children[around[parent].node]!.append(result)
                children[result] = []
                around[parent].left -= size
                around.append((result, size - 1))
            }
            return hidesPresses ? children : nil
        }
        var found: [Node: [Node]] = [:]
        return NodeSource(
            read: { node in
                var reading = read(node)
                if found[node] == nil, reading.role == "AXWebArea", reading.isChromium, let page = nested(in: node) {
                    found.merge(page) { $1 }
                }
                reading.children = found[node] ?? reading.children
                return reading
            },
            actions: actions, isFocusable: isFocusable
        )
    }
}
