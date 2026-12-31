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
    /// What shows of it, scroll areas inside it included, as rectangles that do not overlap.
    public let visible: [CGRect]
    public let hitPoint: CGPoint
    /// Whether it is a part of a page that is no frame, so that nothing says it scrolls.
    public var isSection = false
}

public struct Scan<Node> {
    public enum Stop: Equatable, Sendable {
        case complete, budget, nodeCap, depthCap
        /// Too many windows above to test: some targets may be missing, or listed though covered.
        case hitCap
    }

    public struct Stats: Equatable, Sendable {
        public internal(set) var nodes = 0
        /// Calls made for one element's actions or focusability, beyond the batched reads.
        public internal(set) var extraReads = 0
        public internal(set) var elapsed = Duration.zero
        public internal(set) var stop = Stop.complete
        /// Calls made to apps, serial fallbacks and every walk of a wait for a page included; zero for a fixture.
        public internal(set) var calls = 0
        /// Windows above this one that may hide part of it; nil when they could not be told, so covered targets may be listed.
        public internal(set) var covers: Int?
        /// Chromium had yet to list the page this window holds, or the scan stopped before reaching it.
        public internal(set) var lacksPage = false
        /// Targets and scroll areas listed though a window above may cover them, since tests ran out.
        public internal(set) var unchecked = 0
        /// The section that was to be kept is out of view, and another pane is where it was last hit.
        public internal(set) var isKeptBlocked = false
        public internal(set) var stages = Stages()
    }

    /// Where a live scan's time went; what is left of `elapsed` is the walk's own.
    public struct Stages: Equatable, Sendable {
        /// Finding the focused window.
        public internal(set) var window = Duration.zero
        /// The displays, the window list and its hit tests.
        public internal(set) var covers = Duration.zero
        /// Pauses for Chromium to build a page's tree.
        public internal(set) var page = Duration.zero
        public internal(set) var reads = Duration.zero
        /// Calls for one element's actions or focusability.
        public internal(set) var extraReads = Duration.zero
    }

    /// Null when the window reported no frame.
    public let window: CGRect
    public let epoch: UInt64
    /// In the order the walk met them.
    public internal(set) var clickables: [Clickable]
    public internal(set) var scrollAreas: [ScrollArea]
    /// What the user can choose among: the scroll areas, and after them the sections of pages; none unless the scan looks for those.
    public internal(set) var panes: [ScrollArea]
    /// What gave way to a target, by the target's index.
    let standIns: [Int: Clickable]
    public internal(set) var stats: Stats
    let nodes: [Node]
    /// For each node, how many of the windows above the scanned one are in front of it.
    let fronts: [Int]
    /// The scanned window.
    public internal(set) var root: Node?
    /// The number of each window above, front to back, and then of the scanned one, none where it could not be told; empty when macOS listed no windows.
    var windows: [[Int]] = []
    /// Whether the windows that reach into the scanned one, uvim's aside, are still those that the scan saw, in the same places and order.
    public internal(set) var isUndisturbed: @Sendable () -> Bool = { true }

    /// The element behind an ID, whose process may not be the window's: another one can host a sheet's controls.
    public func node(_ id: ClickableID) -> Node? {
        id.epoch == epoch && nodes.indices.contains(id.index) ? nodes[id.index] : nil
    }

    /// The number of the window that drew an element, none where that could not be told, and nil when macOS listed no windows.
    public func windows(of id: ClickableID) -> [Int]? {
        guard node(id) != nil else { return [] }
        return windows.isEmpty ? nil : windows[fronts[id.index]]
    }

    /// One log line of counts and milliseconds, with nothing the app wrote.
    public var trace: String {
        let stages = stats.stages
        let walk = stats.elapsed - stages.window - stages.covers - stages.page - stages.reads - stages.extraReads
        let times = [
            ("total", stats.elapsed), ("window", stages.window), ("covers", stages.covers), ("page", stages.page),
            ("reads", stages.reads), ("extra", stages.extraReads), ("walk", walk),
        ].map { "\($0)=\(($1 / .milliseconds(1) * 10).rounded() / 10)" }
        return "epoch=\(epoch) stop=\(stats.stop) targets=\(clickables.count) areas=\(scrollAreas.count) nodes=\(stats.nodes) "
            + "calls=\(stats.calls) above=\(stats.covers.map(String.init) ?? "unknown") unchecked=\(stats.unchecked) ms: \(times.joined(separator: " "))"
    }
}

extension Scan: Sendable where Node: Sendable {}
