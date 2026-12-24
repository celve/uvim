import CoreGraphics

/// Names an element within one scan; a scan of another epoch does not answer to it.
public struct ClickableID: Hashable, Sendable {
    public let epoch: UInt64
    let index: Int
}

/// Frames and points are in global screen coordinates with a top-left origin, as AX reports them.
public struct Clickable: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable {
        case button, link, checkbox, menu, tab, row, field, control, generic
    }

    public let id: ClickableID
    public let frame: CGRect
    /// Where a click lands on this element and not on a target inside it or a window above it.
    public let hitPoint: CGPoint
    public let kind: Kind
    public let role: String
    public let subrole: String?
    /// Text from the app: never log it.
    public let title: String?
    public let inWebContent: Bool
}

public struct ScrollArea: Identifiable, Equatable, Sendable {
    public let id: ClickableID
    public let frame: CGRect
    public let hitPoint: CGPoint
}

public struct Scan<Node> {
    public enum Stop: Equatable, Sendable {
        case complete, budget, nodeCap, depthCap
    }

    public struct Stats: Equatable, Sendable {
        public internal(set) var nodes = 0
        /// Calls made for one element's actions or focusability, beyond the batched reads.
        public internal(set) var extraReads = 0
        public internal(set) var elapsed = Duration.zero
        public internal(set) var stop = Stop.complete
    }

    /// Null when the window reported no frame.
    public let window: CGRect
    public let epoch: UInt64
    /// In the order the walk met them.
    public let clickables: [Clickable]
    public let scrollAreas: [ScrollArea]
    public let stats: Stats
    let nodes: [Node]

    /// The element behind an ID, whose process may not be the window's: another one can host a sheet's controls.
    public func node(_ id: ClickableID) -> Node? {
        id.epoch == epoch && nodes.indices.contains(id.index) ? nodes[id.index] : nil
    }
}

extension Scan: Sendable where Node: Sendable {}
