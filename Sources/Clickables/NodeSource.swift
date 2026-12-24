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
    /// `search` lists the links, controls and frames a page shows, in tree order, or answers nil to have the page walked.
    /// `count` says how many of them are in one of them, itself included: they come right after it.
    func searchingPages(_ search: @escaping (Node) -> [Node]?, count: @escaping (Node) -> Int?) -> NodeSource {
        var found: [Node] = []
        var inside: [Node: Range<Int>] = [:]
        func outermost(in range: Range<Int>) -> [Node] {
            var outermost: [Node] = []
            var next = range.lowerBound
            while next < range.upperBound {
                let end = min(next + max(count(found[next]) ?? 1, 1), range.upperBound)
                inside[found[next]] = next + 1..<end
                outermost.append(found[next])
                next = end
            }
            return outermost
        }
        return NodeSource(
            read: { node in
                var reading = read(node)
                if let range = inside[node] {
                    reading.children = outermost(in: range)
                } else if reading.role == "AXWebArea", reading.isChromium, let results = search(node) {
                    found += results
                    reading.children = outermost(in: found.count - results.count..<found.count)
                }
                return reading
            },
            actions: actions, isFocusable: isFocusable
        )
    }
}
