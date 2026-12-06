// MARK: - The verdict table and the retry after a `noEffect` (LIN-3686)

private func verdictSim(_ text: String = "say hello world", caret: Int = 6, store: BeliefStore = BeliefStore(),
                        app: String = "1", fault: (inout Sim) -> Void = { _ in }) -> Sim {
    var sim = Sim(text: text, caret: caret, profile: axProfile)
    sim.emulatesKeys = true
    fault(&sim)
    sim.learn(with: Sim.Learner(store: store, versions: Versions(app: app), probed: axProfile))
    return sim
}

private func swallowsReplace(_ sim: inout Sim) { sim.swallowsReplace = true }
private func swallowsSelect(_ sim: inout Sim) { sim.swallowsSelect = true }

/// The caret, not the selection: without writes no block cursor is drawn.
private func end(_ sim: Sim) -> String {
    "\(sim.text.debugDescription) \(sim.caret) \(sim.state.field.mode)"
}

func testVerdicts() {
    let noEffect = Audit(.noEffect, want: 6..<6, got: 6..<7)
    let written = PhysicalPlan(steps: [.setSelection(6..<7), .settle(Expectation(selection: 6..<7)), .replaceSelection("")])
    precondition(Verdicts.blame(noEffect, plan: written, refuted: .writeSelection, abortedAt: 1) == .writeSelection)
    precondition(Verdicts.blame(noEffect, plan: written, refuted: nil, abortedAt: nil) == .insertText, "the text write it reached")
    precondition(Verdicts.blame(noEffect, plan: written, refuted: nil, abortedAt: 1) == nil, "a run that stopped before it")
    precondition(Verdicts.blame(Audit(.textOff, want: 6..<6, got: 6..<6), plan: written, refuted: .insertText, abortedAt: nil) == nil,
                 "only an undo could go round after text it changed")
    precondition(Verdicts.blame(Audit(.selectionOff, want: 6..<6, got: 8..<8), plan: written, refuted: nil, abortedAt: nil) == .insertText)

    var table = Verdicts()
    table = table.putting(.insertText, offAfter: noEffect)!
    precondition(table.putOff == [.insertText] && table.putting(.insertText, offAfter: Audit(.selectionOff)) == nil)
    precondition(table.putting(.writeSelection, offAfter: noEffect) == nil, "a second way that failed alike puts nothing off")
    for (last, reach) in [(Audit.Verdict.met, Verdicts.Reach.kept), (.noEffect, .withdrawn), (.textOff, .session), (nil, .session)] {
        var closing = table
        precondition(closing.close(after: last) == ([Verdicts.Way(.insertText, failure: .noEffect)], reach) && closing.command.isEmpty)
    }
    var empty = Verdicts()
    precondition(empty.close(after: .met) == ([], nil))

    let reduced = CapabilityResolver.putting(off: [.writeSelection], from: axProfile) { _ in false }
    precondition(!reduced.has(.writeSelection) && !reduced.has(.drawCursor) && reduced.has(.insertText), "a policy goes with its mechanism")
    precondition(CapabilityResolver.putting(off: [.writeSelection], from: axProfile) { $0 == .writeSelection } == axProfile,
                 "the user's On holds")

    // The reach rule through the learner's one entry.
    func learnedWith(_ last: Audit.Verdict?, overridden: Bool = false) -> (Learning.Lesson, Learning.Counts, BeliefStore) {
        var counts = Learning.Counts(verdicts: table)
        var store = BeliefStore()
        let command = Learning.Command(
            observed: Learning.Observation(before: .value, source: .start), run: [], model: ReadModel(answer: .value),
            rung: learnRung, versions: learnVersions, lastAttempt: last
        )
        guard case .learned(let lesson, _) = Learning.learn(from: command, counts: &counts, update: { change in
            change(&store, Provenance()) { _ in overridden }
        }) else { preconditionFailure() }
        return (lesson, counts, store)
    }
    let kept = learnedWith(.met)
    precondition(kept.0.kept == [.insertText] && kept.0.republish && broken(kept.2) == [.insertText])
    precondition(kept.2.beliefs.map(\.failure) == ["no-effect"] && kept.1.verdicts.command.isEmpty && kept.1.verdicts.session.isEmpty)
    precondition(kept.0.traceLines(rung: learnRung, versions: learnVersions).first == "keep q=insertText why=no-effect rung=\(learnRung) ver=1.49.1 → republish")
    let withdrawn = learnedWith(.noEffect)
    precondition(withdrawn.0.kept.isEmpty && withdrawn.2 == BeliefStore() && withdrawn.1.tally.misfit == 1 && !withdrawn.0.republish)
    precondition(withdrawn.0.traceLines(rung: learnRung, versions: learnVersions) == ["withdraw q=insertText why=no-effect model-gap rung=\(learnRung)"])
    let session = learnedWith(nil)
    precondition(session.0.settled.first?.strikes == 1 && broken(session.2) == [.insertText], "one failed run, as the strikes count it")
    precondition(learnedWith(.met, overridden: true).2 == BeliefStore(), "the user's say over the atom")

    // Two ways that fail alike: nothing is kept, and the bell rings once, for the command.
    var bothIgnored = verdictSim(fault: swallowsReplace)
    bothIgnored.ignoredChords = [.deleteBack]
    bothIgnored.type("x")
    precondition(bothIgnored.text == "say hello world" && bothIgnored.retries == 1 && bothIgnored.audits.map(\.verdict) == [.noEffect, .noEffect])
    precondition(bothIgnored.learner!.store == BeliefStore() && bothIgnored.learner!.tally.misfit == 1)
    precondition(bothIgnored.profile.has(.insertText), "the profile is the binding's again once the command is done")
    precondition(bothIgnored.state.field.mode == .normal)

    // A user's On keeps the way, so the profile does not change and the loop does not go round.
    var userOn = verdictSim(fault: swallowsReplace)
    userOn.learner!.config[.insertText] = ConfigChoice(override: .on)
    userOn.resolveBeliefs()
    userOn.type("x")
    precondition(userOn.retries == 0 && userOn.text == "say hello world")

    // No rung to learn against: the command fails as before.
    var unbound = Sim(text: "say hello world", caret: 6, profile: axProfile)
    unbound.swallowsReplace = true
    unbound.type("x")
    precondition(unbound.retries == 0 && unbound.text == "say hello world" && unbound.settleFailures == 1)

    // Across versions: a kept verdict still orders the ways, and one kept for a failure that changed nothing is tried again.
    var slack = verdictSim(fault: swallowsReplace)
    slack.type("x")
    let keptAtOne = slack.learner!.store
    precondition(keptAtOne.beliefs.map(\.appVersion) == ["1"] && keptAtOne.beliefs.map(\.failure) == ["no-effect"])
    var updated = verdictSim(store: keptAtOne, app: "2", fault: swallowsReplace)
    precondition(updated.profile.has(.insertText) && updated.learner!.resolved!.reopened.map(\.capability) == [.insertText])
    updated.type("x")
    precondition(updated.text == "say helo world" && updated.retries == 1 && updated.bells == 0, "the trial costs no failed command")
    precondition(updated.learner!.store.beliefs.map(\.appVersion) == ["2"] && !updated.profile.has(.insertText))
    updated.type("x")
    precondition(updated.text == "say heo world" && updated.retries == 1, "and is made once per version")
    var fixed = verdictSim(store: keptAtOne, app: "2")
    fixed.type("x")
    precondition(fixed.text == "say helo world" && fixed.retries == 0 && fixed.profile.has(.insertText))
    var strikesKept = BeliefStore()
    _ = strikesKept.commit(broken: .insertText, at: "sim|role:AXTextArea", judgedUnder: .value, versions: Versions(app: "1"),
                           provenance: Provenance())
    var ordered = verdictSim(store: strikesKept, app: "2", fault: swallowsReplace)
    precondition(!ordered.profile.has(.insertText), "a verdict from another version orders the ways")
    ordered.type("x")
    precondition(ordered.text == "say helo world" && ordered.retries == 0 && ordered.settleFailures == 0)

    // The fault matrix: from an empty store each command ends as Vim's does, retrying at most once and ringing nothing, and from
    // the store it filled it ends the same without retrying.
    let commands = ["x", "dw", "dd", "D", "ciwbye<Esc>", "cwbye<Esc>", "s!<Esc>", "rx", "~", "J", "l", "w"]
    for (name, fault) in [("swallowsReplace", swallowsReplace), ("swallowsSelect", swallowsSelect)] as [(String, (inout Sim) -> Void)] {
        for keys in commands {
            func run(_ sim: inout Sim) {
                for (index, part) in keys.components(separatedBy: "<Esc>").enumerated() {
                    if index > 0 { sim.feed("<Esc>") }
                    sim.type(part)
                }
            }
            var vim = verdictSim("say hello world\nnext line", caret: 6)
            run(&vim)
            var empty = verdictSim("say hello world\nnext line", caret: 6, fault: fault)
            run(&empty)
            var full = verdictSim("say hello world\nnext line", caret: 6, store: empty.learner!.store, fault: fault)
            run(&full)
            let label = "\(name) \(keys): vim \(end(vim)) empty \(end(empty)) full \(end(full))"
            precondition(end(empty) == end(vim) && empty.bells == 0 && empty.retries <= 1, label)
            precondition(end(full) == end(vim) && full.retries == 0 && full.bells == 0, label)
        }
    }
}
