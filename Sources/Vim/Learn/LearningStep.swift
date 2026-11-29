/// The learning step after each command, shared by the Controller, the Sim and the beliefs file's tests.
public extension Learning {
    /// What a finished command saw, and the field it ran in.
    struct Command: Equatable, Sendable {
        public var observed: Observation
        public var run: [Evidence]
        public var missedRoute: Route?
        /// The focus left during the run, so its checks may have judged keys another field took.
        public var departed = false
        /// Nil for a forced binding, which resolves nothing to learn against.
        public var model: ReadModel?
        /// Nil for a field with no role: no stable key to accumulate against.
        public var rung: String?
        public var editor: String?
        public var versions: Versions

        public var items: [Evidence] { (observed.evidence.map { [$0] } ?? []) + run }
        public var teaching: [Evidence] { items.filter(Learning.teaches) }
    }

    enum Outcome: Equatable, Sendable {
        case learned(Lesson, rung: String)
        case skipped(Skipped)
    }

    enum Skipped: String, Equatable, Sendable {
        case left
        case unbound
        case noRung = "no-rung"
    }

    /// Learns into a store, under the provenance and the user's overrides that go with it.
    typealias Change = (inout BeliefStore, Provenance, _ overridden: (Capability) -> Bool) -> Void

    /// What this process has counted at each rung; a relaunch starts over.
    struct Counts: Equatable, Sendable {
        /// Offsets evidence, stored with the read model.
        public internal(set) var tallies: [String: Tally] = [:]
        /// Refuted runs in a row and missed routes, which are not stored.
        public internal(set) var strikes: [String: Strikes] = [:]

        public init() {}

        /// `update` applies the change to the host's store, again if that changed meanwhile; one that throws adds no strike.
        public mutating func learn(from command: Command, update: (Change) throws -> Void) rethrows -> Outcome {
            guard !command.departed else { return .skipped(.left) }
            guard let model = command.model else { return .skipped(.unbound) }
            guard let rung = command.rung else { return .skipped(.noRung) }
            let observed = command.observed
            if observed.source.observes {
                for item in command.items { tallies[rung, default: Tally()].count(item) }
            }
            // A run that only passes teaches nothing, so it clears its strikes here or nowhere.
            strikes[rung]?.pass(command.run)
            if let route = command.missedRoute {
                strikes[rung, default: Strikes()].miss(route, judgedUnder: observed.after, app: command.versions.app)
            }
            var lesson = Lesson()
            guard !command.teaching.isEmpty || observed.after != model.answer else { return .learned(lesson, rung: rung) }
            let before = strikes[rung] ?? Strikes()
            let tally = tallies[rung] ?? Tally()
            var after = before
            try update { store, provenance, overridden in
                // Each try counts from the same strikes.
                after = before
                lesson = Learning.learn(
                    store: &store, strikes: &after, rung: rung, editor: command.editor, versions: command.versions,
                    model: model, observed: observed, run: command.run, overridden: overridden, provenance: provenance, tally: tally
                )
            }
            strikes[rung] = after.isEmpty ? nil : after
            return .learned(lesson, rung: rung)
        }
    }
}
