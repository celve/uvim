/// Refuted runs in a row of each write or key at one rung, this process, `Verdicts`' session reach; the `limit`th switches it off.
/// A pass breaks the row, except for runs a paragraph edge struck, which only a pass that checked that edge for the way breaks.
public struct Strikes: Equatable, Sendable {
    public static let limit = 3

    /// The opt-in app keys (`nativeMotions`) keep the one-miss rule, and so does a text write the audit found changed nothing.
    public static func limit(for capability: Capability, why: Evidence.Why) -> Int {
        if capability == .wordKeys || capability == .paragraphKeys { return 1 }
        return capability == .insertText && why == .noEffect ? 1 : limit
    }

    /// The ways an attempt that met its goal used, and the paragraph edges its settles checked each at.
    public struct Pass: Equatable, Sendable, ExpressibleByArrayLiteral {
        public var ways: Set<Capability>
        public var edges: [Capability: Set<Expectation.Edge>]

        public init(ways: Set<Capability> = [], edges: [Capability: Set<Expectation.Edge>] = [:]) {
            self.ways = ways
            self.edges = edges
        }

        public init(arrayLiteral ways: Capability...) {
            self.init(ways: Set(ways))
        }
    }

    private struct Count: Equatable, Sendable {
        var judgedUnder: OffsetsAnswer
        var app: String?
        var runs: Int
        /// The runs a paragraph edge struck, and at which edges.
        var edgeRuns = 0
        var edges: Set<Expectation.Edge> = []

        var total: Int { runs + edgeRuns }
    }

    private var counts: [Capability: Count] = [:]

    /// Optional routes that missed here, which no later pass brings back (LIN-1686).
    private var missed: [Route: Count] = [:]

    public init() {}

    public var isEmpty: Bool { counts.isEmpty && missed.isEmpty }

    public func runs(_ capability: Capability) -> Int { counts[capability]?.total ?? 0 }

    /// The ways of an attempt that met its goal clear their counts, the runs an edge struck only where it checked every such edge.
    public mutating func pass(_ pass: Pass) {
        for way in pass.ways {
            guard var count = counts[way] else { continue }
            count.runs = 0
            if count.edges.isSubset(of: pass.edges[way] ?? []) { (count.edgeRuns, count.edges) = (0, []) }
            counts[way] = count.total == 0 ? nil : count
        }
    }

    /// One miss ends an optional route: counting reaches the same landing without it.
    public mutating func miss(_ route: Route, judgedUnder offsets: OffsetsAnswer, app: String?) {
        missed[route] = Count(judgedUnder: offsets, app: app, runs: 1)
    }

    /// The routes to plan without under this offsets answer and app version.
    public func missed(judgedUnder offsets: OffsetsAnswer, app: String?) -> Set<Route> {
        Set(missed.filter { $0.value.judgedUnder == offsets && $0.value.app == app }.keys)
    }

    /// The runs in a row so far, this one included, `edge` where a paragraph edge struck it; a strike under another offsets answer
    /// or app version starts over.
    mutating func strike(_ capability: Capability, judgedUnder offsets: OffsetsAnswer, app: String?, edge: Expectation.Edge? = nil) -> Int {
        var count = counts[capability] ?? Count(judgedUnder: offsets, app: app, runs: 0)
        if count.judgedUnder != offsets || count.app != app { count = Count(judgedUnder: offsets, app: app, runs: 0) }
        if let edge {
            count.edgeRuns += 1
            count.edges.insert(edge)
        } else {
            count.runs += 1
        }
        counts[capability] = count
        return count.total
    }

    mutating func clear(_ capability: Capability) {
        counts[capability] = nil
    }
}
