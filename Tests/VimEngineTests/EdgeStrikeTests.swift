// MARK: - Strikes a paragraph edge struck, between passes elsewhere (LIN-3846)

/// Slack's composer on 2026-12-10: a selection write whose end is a line's end, then a ⇧← the field drops, leaves that end past
/// the break, while carets written inside a line land.
private func slackSim(_ text: String = "say hello\nnext line\nthird", caret: Int = 5) -> Sim {
    var sim = Sim(text: text, caret: caret, profile: axProfile)
    sim.emulatesKeys = true
    sim.emptyParagraphs = true
    sim.webContent = true
    sim.writesHoldNextArrow = true
    sim.learn(with: Sim.Learner(chromium: true, probed: axProfile))
    return sim
}

/// One command, with no time left to put the field back for a second attempt, as the live burst had none.
private func pressed(_ keys: String, _ sim: inout Sim) {
    sim.retryBudget = 1
    sim.type(keys)
}

private func runs(_ sim: Sim) -> Int { sim.learner!.verdicts.session.runs(.writeSelection) }

func testEdgeStrikes() {
    var strikes = Strikes()
    _ = strikes.strike(.writeSelection, judgedUnder: .value, app: "1", edge: .paragraphEnd)
    strikes.pass([.writeSelection])
    precondition(strikes.runs(.writeSelection) == 1, "a pass that checked no edge")
    precondition(strikes.strike(.writeSelection, judgedUnder: .value, app: "1") == 2)
    strikes.pass([.writeSelection])
    precondition(strikes.runs(.writeSelection) == 1, "sol, round 1: a run no edge struck clears as before")
    strikes.pass(Strikes.Pass(ways: [.writeSelection], edges: [.writeSelection: [.paragraphStart]]))
    precondition(strikes.runs(.writeSelection) == 1, "sol, round 1: nor does another edge")
    strikes.pass(Strikes.Pass(ways: [.writeSelection], edges: [.writeSelection: [.paragraphEnd]]))
    precondition(strikes.isEmpty, "one that checked the same edge")
    _ = strikes.strike(.writeSelection, judgedUnder: .value, app: "1", edge: .paragraphEnd)
    _ = strikes.strike(.writeSelection, judgedUnder: .value, app: "1", edge: .paragraphStart)
    strikes.pass(Strikes.Pass(ways: [.writeSelection], edges: [.writeSelection: [.paragraphEnd]]))
    precondition(strikes.runs(.writeSelection) == 1, "sol, round 2: each edge's runs clear apart")

    let plan = { (keys: String, caret: Int) -> PhysicalPlan in
        let snapshot = FieldSnapshot(capabilities: axProfile, text: "say hello\nnext line\nthird", selection: caret..<caret,
                                     webContent: true, breaks: ParagraphBreaks(offsets: [9, 19]))
        return PhysicalPlanner.planning(LogicalPlanner.plan(RawCommand(keys), state: .initial), snapshot: snapshot).plan
    }
    precondition(plan("D", 5).pass.edges[.writeSelection] == [.paragraphEnd] && plan("h", 5).pass.edges.isEmpty)

    // Where the field can be put back, the first failure is compared at once and kept.
    var compared = slackSim()
    compared.type("D")
    precondition(compared.text == "say h\nnext line\nthird" && compared.retries == 1 && compared.audits.map(\.verdict) == [.selectionOff, .met])
    precondition(compared.learner!.lessons.last!.kept == [.writeSelection])

    // The burst at 20:42: failures at a line's end, each between commands that wrote carets inside a line.
    var burst = slackSim()
    for keys in ["D", "h", "D", "l", "D"] { pressed(keys, &burst) }
    let audits = burst.audits.map(\.verdict)
    precondition(audits.filter { $0 == .selectionOff }.count == 3 && burst.retries == 0, "\(audits)")
    precondition(burst.learner!.lessons.last!.traceLines(rung: "r", versions: Versions(app: "1")).first
        == "commit q=writeSelection why=selection-off rung=r ver=1 → republish")
    precondition(!burst.profile.has(.writeSelection) && runs(burst) == 0)

    // A write at a line's end that lands breaks the row.
    var landed = slackSim()
    pressed("D", &landed)
    landed.writesHoldNextArrow = false
    pressed("$", &landed)
    landed.writesHoldNextArrow = true
    pressed("b", &landed)
    pressed("D", &landed)
    precondition(runs(landed) == 1 && landed.profile.has(.writeSelection))

    // sol, round 1: one at a paragraph's start does not, as it checks the other edge.
    var started = slackSim()
    pressed("D", &started)
    pressed("j0", &started)
    precondition(runs(started) == 1 && started.audits.count == 1, "\(started.audits.map(\.verdict))")

    // sol, round 2: with both edges struck, a pass at one clears that edge's runs alone.
    var sides = slackSim()
    pressed("D", &sides)
    sides.writesHoldNextArrow = false
    sides.selection = 9..<9
    sides.swallowsSelect = true
    pressed("w", &sides)
    sides.swallowsSelect = false
    pressed("b", &sides)
    precondition(runs(sides) == 2, "\(runs(sides))")
    pressed("$", &sides)
    sides.writesHoldNextArrow = true
    pressed("b", &sides)
    pressed("D", &sides)
    precondition(runs(sides) == 2 && sides.profile.has(.writeSelection), "\(runs(sides))")

    // sol, round 1: an edge's strike keeps no other failure past a pass.
    var mixed = slackSim()
    pressed("D", &mixed)
    for index in 0..<4 {
        mixed.swallowsSelect = index.isMultiple(of: 2)
        pressed("h", &mixed)
        mixed.swallowsSelect = false
    }
    precondition(runs(mixed) == 1 && mixed.profile.has(.writeSelection), "\(runs(mixed))")

    // sol, round 1: a retry that ends in another failure keeps the edge the first attempt missed at.
    var retried = slackSim()
    retried.ignoredChords = [.selectRight]
    for keys in ["D", "h", "D", "h", "D"] { retried.type(keys) }
    precondition(retried.retries == 3 && !retried.profile.has(.writeSelection), "\(retried.audits.map(\.verdict)) \(runs(retried))")
}
