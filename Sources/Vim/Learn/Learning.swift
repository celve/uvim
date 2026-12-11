/// The learner's rules, shared by the Controller and the Sim.
public enum Learning {
    public struct Observation: Equatable, Sendable {
        public var before: OffsetsAnswer
        public var source: OffsetsSource
        public var evidence: Evidence?
        public var after: OffsetsAnswer

        public init(before: OffsetsAnswer, source: OffsetsSource, evidence: Evidence? = nil, after: OffsetsAnswer? = nil) {
            self.before = before
            self.source = source
            self.evidence = evidence
            self.after = after ?? before
        }
    }

    /// A move toward safety takes effect on the snapshot that saw it.
    public static func observe(
        _ reads: FieldReads, before: OffsetsAnswer, source: OffsetsSource, newEngine: Bool
    ) -> Observation {
        guard source.observes, let evidence = reads.evidence(current: before) else {
            return Observation(before: before, source: source)
        }
        return Observation(
            before: before, source: source, evidence: evidence, after: before.next(evidence.outcome, newEngine: newEngine)
        )
    }

    public struct Move: Equatable, Sendable {
        public let from: OffsetsAnswer
        public let to: OffsetsAnswer
        public let why: Evidence.Why
    }

    public enum Skip: String, Equatable, Sendable {
        case userOverride = "user-override"
        case alreadyCommitted = "already-committed"
        /// Fewer refuted runs in a row than `Strikes.limit` asks for.
        case strike
        /// A `textOff` no other way met the goal after, which stays in the session: kept, it would decide what a later command
        /// does where this one could not.
        case uncompared
    }

    public struct Lesson: Equatable, Sendable {
        public var move: Move?
        /// The read model was written, by a move or an anchor.
        public var recorded = false
        /// The write or key the run refuted, committed broken unless `skip` says why not.
        public var refuted: Evidence?
        public var skip: Skip?
        /// Its refuted runs in a row, this one included.
        public var strikes = 0
        /// The editor rung the committed verdict was also recorded at.
        public var promoted: String?
        /// The ways the command put off, as its close settled each.
        public var settled: [Settled] = []
        public var republish = false

        public var committed: Capability? { skip == nil ? refuted?.question.capability : nil }

        /// The ways another way's success broke here at once.
        public var kept: [Capability] { settled.filter { $0.reach == .kept && $0.committed }.map(\.way.capability) }
    }

    /// One way a command put off, once its close has settled it.
    public struct Settled: Equatable, Sendable {
        public let way: Verdicts.Way
        public let reach: Verdicts.Reach
        /// Its failed runs in a row, in the session reach.
        public var strikes = 0
        public var committed = false
        public var promoted: String?
        public var skip: Skip?
        /// Its verdict on trial at this app version was dated to it, unchanged.
        public var tried = false
    }

    /// Whether its question's rule can act on it: a write or key only when refuted.
    public static func teaches(_ evidence: Evidence) -> Bool {
        evidence.question == .offsets ? evidence.informative : evidence.outcome == .refutes
    }

    /// The snapshot's offsets evidence already moved its answer, so `run` holds the command's settles alone.
    public static func learn(
        store: inout BeliefStore, strikes: inout Strikes, rung: String, editor: String? = nil, versions: Versions, model: ReadModel,
        observed snapshot: Observation, run: [Evidence], passed: Strikes.Pass = [], audit: Audit.Verdict? = nil,
        putOff: [Verdicts.Way] = [],
        reach: Verdicts.Reach? = nil,
        overridden: (Capability) -> Bool, provenance: Provenance, tally: Tally
    ) -> Lesson {
        var lesson = Lesson()
        var answer = snapshot.after
        var why = snapshot.evidence?.why
        if snapshot.source.observes {
            for item in run where item.question == .offsets {
                let next = answer.next(item.outcome, newEngine: model.newEngine)
                if next != answer { (answer, why) = (next, item.why) }
            }
            let moved = answer != snapshot.before
            if moved {
                lesson.recorded = store.record(offsets: answer, at: rung, versions: versions, provenance: provenance, tally: tally)
            } else if snapshot.source == .start, answer != .value, snapshot.evidence?.informative == true {
                // An anchor dates the engine, so a later engine can restore `value`.
                lesson.recorded = store.record(
                    offsets: answer, at: rung, anchor: true, versions: versions, provenance: provenance, tally: tally
                )
            }
            if moved, let why { lesson.move = Move(from: snapshot.before, to: answer, why: why) }
        }
        lesson.republish = answer != model.answer || lesson.recorded
        strikes.pass(passed)
        func settle(_ way: Verdicts.Way, _ reach: Verdicts.Reach) -> Settled {
            var settled = Settled(way: way, reach: reach)
            guard reach != .withdrawn else { return settled }
            guard !overridden(way.capability) else {
                settled.skip = .userOverride
                return settled
            }
            if reach == .session {
                let refuted = run.first { $0.outcome == .refutes && $0.question.capability == way.capability }
                settled.strikes = strikes.strike(way.capability, judgedUnder: snapshot.after, app: versions.app, why: refuted?.why)
                guard way.failure != .textOff else {
                    settled.skip = .uncompared
                    return settled
                }
                guard settled.strikes >= Strikes.limit(for: way.capability, why: Evidence.Why(way.failure)) else {
                    settled.skip = .strike
                    return settled
                }
            }
            strikes.clear(way.capability)
            guard store.commit(
                broken: way.capability, at: rung, editor: editor, judgedUnder: snapshot.after, failure: way.failure,
                versions: versions, provenance: provenance
            ) else {
                settled.skip = .alreadyCommitted
                return settled
            }
            settled.committed = true
            settled.promoted = store.promote(
                broken: way.capability, from: rung, editor: editor, judgedUnder: snapshot.after, versions: versions,
                provenance: provenance
            )
            return settled
        }
        for way in putOff {
            guard let reach else { break }
            var settled = settle(way, reach)
            // Whatever the trial showed, the way has had it at this version.
            if !settled.committed { settled.tried = store.tried(way.capability, at: rung, versions: versions) }
            if settled.committed || settled.tried { lesson.republish = true }
            lesson.settled.append(settled)
        }
        // A run ends at its first failed settle, so it refutes one write or key at most; the command's ways are the table's to
        // judge, and a comparison that failed alike blames no way.
        if reach != .withdrawn,
           let refuted = run.first(where: { $0.outcome == .refutes && $0.question.capability != nil }),
           let capability = refuted.question.capability, !putOff.contains(where: { $0.capability == capability }) {
            lesson.refuted = refuted
            if overridden(capability) {
                lesson.skip = .userOverride
                return lesson
            }
            lesson.strikes = strikes.strike(capability, judgedUnder: snapshot.after, app: versions.app, why: refuted.why)
            guard audit != .textOff else {
                lesson.skip = .uncompared
                return lesson
            }
            // The audit, not the guard, says whether the write changed nothing.
            let why = audit == .noEffect ? .noEffect : refuted.why
            guard lesson.strikes >= Strikes.limit(for: capability, why: why) else {
                lesson.skip = .strike
                return lesson
            }
            strikes.clear(capability)
            // A run the audit found changed no text was harmless, so a later app version tries its way again.
            let harmless = audit == .noEffect || audit == .selectionOff ? audit : nil
            if store.commit(
                broken: capability, at: rung, editor: editor, judgedUnder: snapshot.after, failure: harmless, versions: versions,
                provenance: provenance
            ) {
                lesson.republish = true
                lesson.promoted = store.promote(
                    broken: capability, from: rung, editor: editor, judgedUnder: snapshot.after, versions: versions,
                    provenance: provenance
                )
            } else {
                lesson.skip = .alreadyCommitted
            }
        }
        return lesson
    }
}

// MARK: - Recorder

extension Learning.Lesson {
    func traceLines(rung: String, versions: Versions) -> [String] {
        var lines: [String] = []
        if let move {
            lines.append("offsets \(move.from.rawValue)→\(move.to.rawValue) why=\(move.why.rawValue) rung=\(rung) engine=\(versions.engineKey)")
        } else if recorded {
            lines.append("offsets anchored rung=\(rung) engine=\(versions.engineKey)")
        }
        if let refuted {
            let fields = "q=\(refuted.question.rawValue) why=\(refuted.why.rawValue)"
            switch skip {
            case .strike?:
                let limit = refuted.question.capability.map { Strikes.limit(for: $0, why: refuted.why) } ?? Strikes.limit
                lines.append("strike \(strikes)/\(limit) \(fields) rung=\(rung)")
            case let skip?: lines.append("skip=\(skip.rawValue) \(fields)")
            case nil:
                lines.append("commit \(fields) rung=\(rung) ver=\(versions.app ?? "nil")")
                if let promoted { lines.append("promote \(fields) rung=\(promoted)") }
            }
        }
        for item in settled {
            let fields = "q=\(item.way.capability.rawValue) why=\(item.way.failure.rawValue)"
            let tried = item.tried ? " tried ver=\(versions.app ?? "nil")" : ""
            switch (item.reach, item.skip) {
            case (.withdrawn, _): lines.append("withdraw \(fields) model-gap rung=\(rung)\(tried)")
            case (_, .strike?):
                let limit = Strikes.limit(for: item.way.capability, why: Evidence.Why(item.way.failure))
                lines.append("strike \(item.strikes)/\(limit) \(fields) rung=\(rung)\(tried)")
            case (_, let skip?): lines.append("skip=\(skip.rawValue) \(fields)\(tried)")
            case (let reach, nil):
                lines.append("\(reach == .kept ? "keep" : "commit") \(fields) rung=\(rung) ver=\(versions.app ?? "nil")")
                if let promoted = item.promoted { lines.append("promote \(fields) rung=\(promoted)") }
            }
        }
        if republish {
            if lines.isEmpty { lines.append("offsets changed rung=\(rung)") }
            lines[lines.count - 1] += " → republish"
        }
        return lines
    }
}
