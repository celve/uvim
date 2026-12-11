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

func testEdgeStrikes() {
    var strikes = Strikes()
    _ = strikes.strike(.writeSelection, judgedUnder: .value, app: "1", why: .edge)
    strikes.pass([.writeSelection])
    precondition(strikes.runs(.writeSelection) == 1, "a pass that checked no edge")
    strikes.pass(Strikes.Pass(ways: [.writeSelection], edges: [.writeSelection]))
    precondition(strikes.isEmpty, "one that checked an edge")
    _ = strikes.strike(.writeSelection, judgedUnder: .value, app: "1", why: .moved)
    strikes.pass([.writeSelection])
    precondition(strikes.isEmpty, "another rule's strike clears as before")

    let plan = { (keys: String, caret: Int) -> PhysicalPlan in
        let snapshot = FieldSnapshot(capabilities: axProfile, text: "say hello\nnext line\nthird", selection: caret..<caret,
                                     webContent: true, breaks: ParagraphBreaks(offsets: [9, 19]))
        return PhysicalPlanner.planning(LogicalPlanner.plan(RawCommand(keys), state: .initial), snapshot: snapshot).plan
    }
    precondition(plan("D", 5).pass.edges.contains(.writeSelection) && plan("h", 5).pass.edges.isEmpty)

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
    precondition(!burst.profile.has(.writeSelection) && burst.learner!.verdicts.session.isEmpty)

    // A write at a line's end that lands breaks the row.
    var landed = slackSim()
    pressed("D", &landed)
    landed.writesHoldNextArrow = false
    pressed("$", &landed)
    landed.writesHoldNextArrow = true
    pressed("b", &landed)
    pressed("D", &landed)
    precondition(landed.learner!.verdicts.session.runs(.writeSelection) == 1 && landed.profile.has(.writeSelection))
}
