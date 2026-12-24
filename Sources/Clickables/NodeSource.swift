import CoreGraphics

/// One element's batched read.
public struct Reading<Node> {
    public var role: String?
    public var subrole: String?
    public var title: String?
    public var frame: CGRect?
    /// Nil when the element does not say, which counts as enabled.
    public var enabled: Bool?
    public var children: [Node]

    public init(
        role: String?, subrole: String? = nil, title: String? = nil, frame: CGRect? = nil, enabled: Bool? = nil, children: [Node] = []
    ) {
        self.role = role
        self.subrole = subrole
        self.title = title
        self.frame = frame
        self.enabled = enabled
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
}
