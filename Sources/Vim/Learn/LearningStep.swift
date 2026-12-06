/// The learning step after each command, shared by the Controller, the Sim and the beliefs file's tests.
public extension Learning {
    /// What a finished command saw, and the field it ran in.
    struct Command: Equatable, Sendable {
        public var observed: Observation
        /// What the guard that stopped the run taught.
        public var run: [Evidence]
        /// The ways of an attempt that met its goal, which clear their strikes.
        public var passed: Set<Capability> = []
        public var missedRoute: Route?
        /// The focus left during the run, so its checks may have judged keys another field took.
        public var departed = false
        /// The host counted the snapshot's evidence as it read it, as the Sim does.
        public var snapshotCounted = false
        /// Nil for a forced binding, which resolves nothing to learn against.
        public var model: ReadModel?
        /// Nil for a field with no role: no stable key to accumulate against.
        public var rung: String?
        public var editor: String?
        public var versions: Versions
        /// The audit's class for the attempt the run is from, and whether that attempt ran with every way the command put off off.
        public var audit: Audit.Verdict?
        public var compared = false
        /// The text that attempt left, which tells two `textOff` results apart.
        public var result: String?
        /// The undo of an attempt that put a way off did not bring the text back, so nothing compared that way with another.
        public var unrestored = false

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

    /// What a host has counted, at one rung in the Controller; a relaunch starts over.
    struct Counts: Equatable, Sendable {
        /// Offsets evidence, stored with the read model, and the model gaps two ways that failed alike showed.
        public var tally = Tally()
        /// The ways put off for this command and the session's refuted runs in a row and missed routes, which are not stored.
        public var verdicts = Verdicts()

        public init(tally: Tally = Tally(), verdicts: Verdicts = Verdicts()) {
            self.tally = tally
            self.verdicts = verdicts
        }
    }

    /// `update` applies the change to the host's store, again if that changed meanwhile; one that throws adds no strike.
    static func learn(
        from command: Command, counts: inout Counts, update: (Change) throws -> Void
    ) rethrows -> Outcome {
        // The command's ways close whatever it learns: a lesson outlasts the command only through the store or the strikes.
        let (putOff, reach) = counts.verdicts.close(after: command.compared ? command.audit : nil, result: command.result)
        guard !command.departed else { return .skipped(.left) }
        guard let model = command.model else { return .skipped(.unbound) }
        guard let rung = command.rung else { return .skipped(.noRung) }
        let observed = command.observed
        if observed.source.observes {
            for item in command.snapshotCounted ? command.run : command.items { counts.tally.count(item) }
        }
        // Two ways that failed alike, or text off that no way is blamed for, is a gap in uvim's model of the field.
        if reach == .withdrawn || command.audit == .textOff && putOff.isEmpty && command.teaching.isEmpty {
            counts.tally.misfit += 1
        }
        // A run that only passes teaches nothing, so it clears its strikes here or nowhere.
        counts.verdicts.session.pass(command.passed)
        if let route = command.missedRoute {
            counts.verdicts.session.miss(route, judgedUnder: observed.after, app: command.versions.app)
        }
        var lesson = Lesson()
        guard !command.teaching.isEmpty || observed.after != model.answer || !putOff.isEmpty else {
            return .learned(lesson, rung: rung)
        }
        let before = counts
        var after = before.verdicts.session
        try update { store, provenance, overridden in
            // Each try counts from the same strikes.
            after = before.verdicts.session
            lesson = learn(
                store: &store, strikes: &after, rung: rung, editor: command.editor, versions: command.versions, model: model,
                observed: observed, run: command.run, passed: command.passed, audit: command.audit, putOff: putOff, reach: reach,
                unrestored: command.unrestored, overridden: overridden,
                provenance: provenance, tally: before.tally
            )
        }
        counts.verdicts.session = after
        return .learned(lesson, rung: rung)
    }
}

public extension [String: Learning.Counts] {
    /// The counts at `rung`; a field with none keeps none.
    subscript(at rung: String?) -> Learning.Counts {
        get { rung.flatMap { self[$0] } ?? Learning.Counts() }
        set { if let rung { self[rung] = newValue } }
    }
}
