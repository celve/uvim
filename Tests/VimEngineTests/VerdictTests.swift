// MARK: - The verdict table and the retry after a `noEffect` (LIN-3686)

private func verdictSim(_ text: String = "say hello world", caret: Int = 6, profile: CapabilityProfile = axProfile,
                        store: BeliefStore = BeliefStore(), app: String = "1", fault: (inout Sim) -> Void = { _ in }) -> Sim {
    var sim = Sim(text: text, caret: caret, profile: profile)
    sim.emulatesKeys = true
    fault(&sim)
    sim.learn(with: Sim.Learner(store: store, versions: Versions(app: app), probed: profile))
    return sim
}

/// A field read only around the caret, which plans no move to an offset.
private let windowed = removing([.drawCursor, .wholeDocument], from: axProfile)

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
    let checked = PhysicalPlan(steps: written.steps + [.settle(Expectation(selection: 6..<6, length: 14))])
    precondition(Verdicts.blame(noEffect, plan: checked, refuted: nil, abortedAt: 3) == nil, "a check after the write that blamed nothing")
    // LIN-3694: a `textOff` blames as the others do, and typing over a written selection before the text write.
    let textOff = Audit(.textOff, want: 6..<6, got: 6..<6)
    precondition(Verdicts.blame(textOff, plan: written, refuted: .writeSelection, abortedAt: 1) == .writeSelection)
    precondition(Verdicts.blame(textOff, plan: written, refuted: nil, abortedAt: nil) == .insertText)
    let typedOver = PhysicalPlan(steps: [.setSelection(6..<7), .settle(Expectation(selection: 6..<7)), .typeText("x")])
    precondition(Verdicts.blame(textOff, plan: typedOver, refuted: nil, abortedAt: nil) == .typeOver)
    precondition(Verdicts.blame(noEffect, plan: typedOver, refuted: nil, abortedAt: nil) == nil, "typing that changed nothing")
    precondition(Verdicts.blame(Audit(.caretOff, want: 6..<6, got: 7..<7), plan: written, refuted: nil, abortedAt: nil) == nil)
    precondition(Verdicts.blame(Audit(.selectionOff, want: 6..<6, got: 8..<8), plan: written, refuted: nil, abortedAt: nil) == .insertText)


    var table = Verdicts()
    table = table.putting(.insertText, offAfter: noEffect)!
    precondition(table.putOff == [.insertText] && table.putting(.insertText, offAfter: Audit(.selectionOff)) == nil)
    precondition(table.putting(.writeSelection, offAfter: noEffect) == nil, "a second way that failed alike puts nothing off")
    for (last, reach) in [(Audit.Verdict.met, Verdicts.Reach.kept), (.caretOff, .session), (.noEffect, .withdrawn), (.textOff, .session),
                          (nil, .session)] {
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
            rung: learnRung, versions: learnVersions, audit: last, compared: true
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
    precondition(bothIgnored.state.field.mode == .normal && bothIgnored.bells == 1, "the bell the last attempt held, once")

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
    // sol, round 1: a trial where both ways fail alike is still the version's one trial.
    var bothAtTwo = verdictSim(store: keptAtOne, app: "2", fault: swallowsReplace)
    bothAtTwo.ignoredChords = [.deleteBack]
    bothAtTwo.type("x")
    precondition(bothAtTwo.retries == 1 && bothAtTwo.learner!.store.beliefs.map(\.appVersion) == ["2"] && !bothAtTwo.profile.has(.insertText))
    precondition(bothAtTwo.learner!.lessons.last!.traceLines(rung: "r", versions: Versions(app: "2"))
        == ["withdraw q=insertText why=no-effect model-gap rung=r tried ver=2 → republish"])
    bothAtTwo.type("x")
    precondition(bothAtTwo.retries == 1, "and no second one")
    // sol, round 2: with no time to go round, the strikes' verdict keeps the failure's class, so the next version tries again.
    var noTime = verdictSim(store: keptAtOne, app: "2", fault: swallowsReplace)
    noTime.retryBudget = 0
    noTime.type("x")
    precondition(noTime.retries == 0 && noTime.learner!.store.beliefs.map(\.failure) == ["no-effect"])
    precondition(noTime.learner!.store.beliefs.map(\.appVersion) == ["2"])
    var three = verdictSim(store: noTime.learner!.store, app: "3")
    precondition(three.profile.has(.insertText))
    three.type("x")
    precondition(three.text == "say helo world" && three.retries == 0)
    var strikesKept = BeliefStore()
    _ = strikesKept.commit(broken: .insertText, at: "sim|role:AXTextArea", judgedUnder: .value, versions: Versions(app: "1"),
                           provenance: Provenance())
    var ordered = verdictSim(store: strikesKept, app: "2", fault: swallowsReplace)
    precondition(!ordered.profile.has(.insertText), "a verdict from another version orders the ways")
    ordered.type("x")
    precondition(ordered.text == "say helo world" && ordered.retries == 0 && ordered.settleFailures == 0)

    // sol, round 1: a field that cannot be put back keeps one verdict, from the table, and no strike from the run as well.
    var stuck = verdictSim(profile: windowed, fault: swallowsReplace)
    stuck.ignoredChords = [.left]
    stuck.type("x")
    let stuckLesson = stuck.learner!.lessons.last!
    precondition(stuck.retries == 0 && stuckLesson.refuted == nil && stuckLesson.settled.map(\.reach) == [.session])
    precondition(stuck.learner!.verdicts.session.isEmpty && !stuck.profile.has(.insertText))

    // sol, round 1: two ways that fail alike strike neither, the line-end key the second one used included.
    var alike = verdictSim("say hello world\nnext line", profile: writeKeys, fault: swallowsSelect)
    alike.ignoredChords = [Chord.paragraphEnd.shifted]
    alike.type("D")
    precondition(alike.audits.map(\.verdict) == [.noEffect, .noEffect] && alike.learner!.lessons.last!.settled.map(\.reach) == [.withdrawn])
    precondition(alike.learner!.lessons.last!.refuted == nil && alike.learner!.verdicts.session.isEmpty && alike.learner!.tally.misfit == 1)

    // Three attempts: a write, then the line-end key, each put off in turn, and both kept once counted arrows meet the goal.
    var third = verdictSim("say hello world\nnext line", profile: writeKeys, fault: swallowsSelect)
    third.reboundChords = [Chord.paragraphEnd.shifted: .selectRight]
    third.type("D")
    precondition(third.text == "say he\nnext line" && third.retries == 2 && third.audits.map(\.verdict) == [.noEffect, .selectionOff, .met])
    precondition(third.learner!.lessons.last!.kept == [.writeSelection, .lineEndKey])

    // sol, round 2: whichever way the caret is put right after it, a retry that left the goal's text keeps the first way.
    var collapsed = verdictSim("abc\nsay hello world", caret: 8, profile: windowed, fault: swallowsReplace)
    collapsed.selectsAfterDelete = true
    collapsed.type("x")
    precondition(collapsed.text == "abc\nsay ello world" && collapsed.selection == 8..<8 && collapsed.retries == 1)
    precondition(collapsed.learner!.lessons.last!.settled.map(\.reach) == [.kept] && collapsed.bells == 0)

    // sol, round 2: below a break in a web field whose offsets are unconfirmed, the put-back counts on the line alone.
    var below = verdictSim("abc\nhello world", caret: 8, fault: swallowsReplace)
    below.webContent = true
    below.type("x")
    precondition(below.text == "abc\nhell world" && below.retries == 1 && below.bells == 0)

    // sol, round 3: a motion whose second way also missed its caret keeps nothing, though the text is the goal's.
    var missed = verdictSim("hello world", caret: 2, profile: noCursorProfile, fault: swallowsSelect)
    missed.reboundChords = [.right: .left]
    missed.type("l")
    precondition(missed.retries == 1 && missed.audits.map(\.verdict) == [.noEffect, .caretOff])
    precondition(missed.learner!.lessons.last!.settled.map(\.reach) == [.session] && missed.learner!.lessons.last!.kept.isEmpty)
    precondition(missed.learner!.store == BeliefStore() && missed.profile.has(.writeSelection))

    // sol, round 3: in a field whose offsets hold, the put-back crosses lines, so `dk` and `d2k` go round as they did before.
    for profile in [axProfile, noCursorProfile] {
        for keys in ["dk", "d2k"] {
            let lines = "one two\nthree four\nfive six\nseven eight"
            var vim = verdictSim(lines, caret: 23, profile: profile)
            vim.type(keys)
            var cold = verdictSim(lines, caret: 23, profile: profile, fault: swallowsReplace)
            cold.type(keys)
            var warm = verdictSim(lines, caret: 23, profile: profile, store: cold.learner!.store, fault: swallowsReplace)
            warm.type(keys)
            let label = "\(keys): vim \(end(vim)) cold \(end(cold)) warm \(end(warm))"
            precondition(end(cold) == end(vim) && end(warm) == end(vim) && cold.retries == 1 && cold.bells == 0, label)
        }
    }

    // sol, round 3: past the deadline a retry types nothing, as it presses nothing.
    var late = verdictSim(fault: swallowsReplace)
    late.type("hl")
    late.retryDeadlinePassed = true
    late.type("rx")
    precondition(late.text == "say hello world" && late.retries == 1, "the block cursor needs no put-back key")
    var putBackLate = verdictSim(fault: swallowsReplace)
    putBackLate.retryDeadlinePassed = true
    putBackLate.type("rx")
    precondition(putBackLate.text == "say hello world" && putBackLate.retries == 0, "nor a put-back key")

    // sol, round 4: a put whose retry pastes, where the deadline passes as the pasteboard is readied, fails and leaves `.` alone.
    var yanked = Sim(text: "say hello world", caret: 4, profile: axProfile)
    yanked.type("yiw")
    var dotted = yanked.state
    dotted.session.lastChange = VimState.ChangeMemory(body: "x")
    for late in [false, true] {
        var put = Sim(text: "say hello world", caret: 0, state: dotted, profile: axProfile)
        put.emulatesKeys = true
        put.swallowsReplace = true
        put.learn(with: Sim.Learner(probed: axProfile))
        put.retryDeadlinePassesInPaste = late
        put.type("P")
        precondition(put.retries == 1 && put.text == (late ? "say hello world" : "hellosay hello world"), "late \(late)")
        precondition(put.state.session.lastChange?.body == (late ? "x" : "P"), "late \(late)")
    }

    // sol, round 1: a retry whose caret Step 2's repair puts on the goal met it, so the first way is kept, not struck.
    var repaired = verdictSim(profile: noCursorProfile, fault: swallowsReplace)
    repaired.selectsAfterDelete = true
    repaired.type("x")
    precondition(repaired.text == "say helo world" && repaired.audits.map(\.verdict) == [.noEffect, .caretOff])
    precondition(repaired.learner!.lessons.last!.settled.map(\.reach) == [.kept] && repaired.learner!.lessons.last!.kept == [.insertText])

    // sol, round 1: the budget is asked before putting the field back and again before the next attempt.
    var spent = verdictSim(fault: swallowsReplace)
    spent.retryBudget = 0
    spent.type("x")
    precondition(spent.retries == 0 && spent.learner!.lessons.last!.refuted?.question == .write(.insertText), "nothing put off")
    var spentRestoring = verdictSim(fault: swallowsReplace)
    spentRestoring.retryBudget = 1
    spentRestoring.type("x")
    precondition(spentRestoring.retries == 0 && spentRestoring.text == "say hello world" && spentRestoring.selection == 6..<6)
    precondition(spentRestoring.learner!.lessons.last!.refuted == nil && spentRestoring.learner!.lessons.last!.settled.map(\.reach) == [.session])

    // The quiet attempts' bell: a retry the smaller profile cannot plan rings once, for the command.
    var rejected = verdictSim("say hello world\nnext line", profile: removing([.wholeDocument], from: noCursorProfile))
    rejected.type("J")
    precondition(rejected.bells == 1 && rejected.retries == 0)

    // The fault matrix: from an empty store each command ends as Vim's does, retrying at most once and ringing nothing, and from
    // the store it filled it ends the same without retrying.
    let commands = ["x", "dw", "dd", "D", "ciwbye<Esc>", "cwbye<Esc>", "s!<Esc>", "rx", "~", "J", "l", "w", "hlx", "viwd", "vllc!<Esc>"]
    let faults: [(String, (inout Sim) -> Void)] = [("swallowsReplace", swallowsReplace), ("swallowsSelect", swallowsSelect)]
    for profile in [axProfile, noCursorProfile, windowed] {
      for (name, fault) in faults {
        for keys in commands {
            func run(_ sim: inout Sim) {
                for (index, part) in keys.components(separatedBy: "<Esc>").enumerated() {
                    if index > 0 { sim.feed("<Esc>") }
                    sim.type(part)
                }
            }
            var vim = verdictSim("say hello world\nnext line", caret: 6, profile: profile)
            run(&vim)
            var empty = verdictSim("say hello world\nnext line", caret: 6, profile: profile, fault: fault)
            run(&empty)
            var full = verdictSim("say hello world\nnext line", caret: 6, profile: profile, store: empty.learner!.store, fault: fault)
            run(&full)
            let label = "\(name) \(keys): vim \(end(vim)) empty \(end(empty)) full \(end(full))"
            precondition(end(empty) == end(vim) && empty.bells == vim.bells && empty.retries <= 1, label)
            precondition(end(full) == end(vim) && full.retries == 0 && full.bells == vim.bells, label)
        }
      }
    }

}
