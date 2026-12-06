/// The learner's verdicts on ways of acting at one rung, each with a reach: this command (`command`), this session (`session`,
/// the strikes in a row), or kept in the beliefs file (`BeliefStore`, which `close` writes to through `Learning.learn`).
public struct Verdicts: Equatable, Sendable {
    /// A way the audit put off for the rest of the command, and the class of the attempt that failed with it.
    public struct Way: Equatable, Sendable {
        public let capability: Capability
        public let failure: Audit.Verdict

        public init(_ capability: Capability, failure: Audit.Verdict) {
            self.capability = capability
            self.failure = failure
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

    /// The way a failed attempt failed by: the write or key its run refuted, else, in a run every check passed, typing over a
    /// selection an AX write made where the text is off (`written` where the one it began with was), else its text write; nil
    /// where its audit is no failure, or where a check the run blamed on nothing stopped it.
    public static func blame(
        _ audit: Audit, plan: PhysicalPlan, refuted: Capability?, abortedAt: Int?, written: Bool = false
    ) -> Capability? {
        guard Audit.failures.contains(audit.verdict) else { return nil }
        if let refuted { return refuted }
        guard abortedAt == nil else { return nil }
        if audit.verdict == .textOff, plan.typesOverWrite(written: written) { return .typeOver }
        return plan.steps.contains { if case .replaceSelection = $0 { return true } else { return false } } ? .insertText : nil
    }

    /// The table with `way` put off after `audit`; nil where it is off already, or the attempt failed as the one before it did.
    public func putting(_ way: Capability, offAfter audit: Audit) -> Verdicts? {
        guard !putOff.contains(way), command.last?.failure != audit.verdict else { return nil }
        var next = self
        next.command.append(Way(way, failure: audit.verdict))
        return next
    }

    /// Settles the command's ways, given the class of the attempt that ran with all of them off, and empties the command reach.
    public mutating func close(after last: Audit.Verdict?) -> (ways: [Way], reach: Reach?) {
        defer { command = [] }
        guard let failed = command.last else { return ([], nil) }
        switch last {
        case .met?: return (command, .kept)
        case failed.failure?: return (command, .withdrawn)
        default: return (command, .session)
        }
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
