/// The learner's verdicts on ways of acting at one rung, each with a reach: this command (`command`), this session (`session`,
/// the strikes in a row), or kept in the beliefs file (`BeliefStore`, which `close` writes to through `Learning.learn`).
public struct Verdicts: Equatable, Sendable {
    /// A way the audit put off for the rest of the command, the class of the attempt that failed with it, for a `textOff` the text
    /// that attempt left, and the paragraph edge a settle of that attempt missed it at.
    public struct Way: Equatable, Sendable {
        public let capability: Capability
        public let failure: Audit.Verdict
        public let result: String?
        public let edge: Expectation.Edge?

        public init(_ capability: Capability, failure: Audit.Verdict, result: String? = nil, edge: Expectation.Edge? = nil) {
            self.capability = capability
            self.failure = failure
            self.result = failure == .textOff ? result : nil
            self.edge = edge
        }

        /// Another attempt failed as this one did: the same class, and for a `textOff` the same text.
        func alike(_ failure: Audit.Verdict?, result: String?) -> Bool {
            failure == self.failure && (failure != .textOff || result == self.result)
        }
    }

    /// What a command's close made of the ways it put off.
    public enum Reach: String, Equatable, Sendable {
        /// Another way met the goal, so each is broken here at once.
        case kept
        /// Another way failed alike, so none was at fault: a gap in uvim's model of the field.
        case withdrawn
        /// Nothing compared them, so each counts as one failed run.
        case session
    }

    public var session = Strikes()
    public private(set) var command: [Way] = []

    public init() {}

    public var putOff: Set<Capability> { Set(command.map(\.capability)) }

    /// Attempts a command makes at most, the first included.
    public static let attempts = 3

    /// The way a failed attempt failed by: the write or key its run refuted, else, in a run every check passed, typing or ⌫ over a
    /// selection an AX write made where the text is off (`written` where the one it began with was), else its text write, else
    /// a lone break pasted by the route `pasteBreak` decides, where the text is unchanged; nil where its audit is no failure,
    /// or where a check the run blamed on nothing stopped it, unless ⌫ over a written selection came before that check.
    public static func blame(
        _ audit: Audit, plan: PhysicalPlan, refuted: Capability?, abortedAt: Int?, written: Bool = false
    ) -> Capability? {
        guard Audit.failures.contains(audit.verdict) else { return nil }
        if let refuted { return refuted }
        // A check after a ⌫ over a written selection that stopped the run judged what that ⌫ left.
        if let abortedAt {
            let reached = PhysicalPlan(steps: Array(plan.steps.prefix(abortedAt)))
            return audit.verdict == .textOff && reached.deletesOverWrite(written: written) ? .deleteOver : nil
        }
        if audit.verdict == .textOff, plan.typesOverWrite(written: written) { return .typeOver }
        if audit.verdict == .textOff, plan.deletesOverWrite(written: written) { return .deleteOver }
        if plan.steps.contains(where: { if case .replaceSelection = $0 { true } else { false } }) { return .insertText }
        return audit.verdict == .noEffect && plan.pastesBreak ? .pasteBreak : nil
    }

    /// The table with `way` put off after `audit`, whose attempt left `result`; nil where it is off already, or the attempt failed
    /// as the one before it did.
    public func putting(_ way: Capability, offAfter audit: Audit, result: String? = nil, edge: Expectation.Edge? = nil) -> Verdicts? {
        guard !putOff.contains(way), command.last?.alike(audit.verdict, result: result) != true else { return nil }
        var next = self
        next.command.append(Way(way, failure: audit.verdict, result: result, edge: edge))
        return next
    }

    /// Settles the command's ways, given the class of the attempt that ran with all of them off and the text it left, and empties
    /// the command reach.
    public mutating func close(after last: Audit.Verdict?, result: String? = nil) -> (ways: [Way], reach: Reach?) {
        defer { command = [] }
        guard let failed = command.last else { return ([], nil) }
        if last == .met { return (command, .kept) }
        return (command, failed.alike(last, result: result) ? .withdrawn : .session)
    }
}

public extension CapabilityResolver {
    /// `profile` less the ways put off for this command, as a learned verdict takes a mechanism and the policies on it away; the
    /// user's own On holds.
    static func putting(off ways: Set<Capability>, from profile: CapabilityProfile, userSet: (Capability) -> Bool) -> CapabilityProfile {
        var statuses = profile.statuses
        for way in ways where statuses[way] != .unavailable && !userSet(way) { statuses[way] = .unavailable }
        for policy in Capability.allCases where policy.species == .policy {
            if let parent = policy.parent, statuses[parent] != .available, statuses[policy] == .available {
                statuses[policy] = .unavailable
            }
        }
        return CapabilityProfile(statuses: statuses)
    }
}
