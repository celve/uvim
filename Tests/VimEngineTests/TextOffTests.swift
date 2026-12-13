// MARK: - The undo and retry after a `textOff` (LIN-3694)

private func textOffSim(_ profile: CapabilityProfile, store: BeliefStore = BeliefStore(), fault: (inout Sim) -> Void = { _ in }) -> Sim {
    var sim = Sim(text: "say hello world\nnext line", caret: 6, profile: profile)
    sim.emulatesKeys = true
    fault(&sim)
    sim.learn(with: Sim.Learner(store: store, versions: Versions(app: "1"), probed: profile))
    return sim
}

private func ending(_ sim: Sim) -> String {
    "\(sim.text.debugDescription) \(sim.caret) \(sim.state.field.mode)"
}

private func typed(_ keys: String, into sim: inout Sim) {
    for (index, part) in keys.components(separatedBy: "<Esc>").enumerated() {
        if index > 0 { sim.feed("<Esc>") }
        sim.type(part)
    }
}

func testTextOff() {
    let typing = removing([.insertText], from: axProfile)

    // An AX insert that keeps its selection fails its guard: undone, and the same `r` typed instead, which keeps the verdict.
    var beside = textOffSim(axProfile) { $0.insertsBesideSelection = true }
    beside.type("rx")
    precondition(beside.text == "say hexlo world\nnext line" && beside.undos == [.restored] && beside.retries == 1 && beside.bells == 0)
    precondition(beside.learner!.lessons.last!.kept == [.insertText] && !beside.profile.has(.insertText) && beside.stays.isEmpty)

    // An undo that does nothing, or shows only after the wait, leaves text uvim cannot account for: no retry, one beep, and the
    // field as it is, the caret uvim's state follows; the way's failure stays in the session, as no other way met the goal.
    for (name, fault) in [("ignored", { (sim: inout Sim) in sim.ignoredChords = [.undo] }), ("late", { $0.undoesAfterWait = true })] {
        var unrestored = textOffSim(typing) { $0.typesBesideWrittenSelection = true; fault(&$0) }
        unrestored.type("rx")
        precondition(unrestored.undos == [.unrestored] && unrestored.stays == [.unrestored] && unrestored.retries == 0, name)
        precondition(unrestored.bells == 1, name)
        precondition(unrestored.text == "say hexllo world\nnext line" && unrestored.selection == 7..<7, name)
        let settled = unrestored.learner!.lessons.last!.settled
        precondition(settled.map(\.reach) == [.session] && settled[0].skip == .uncompared, name)
        precondition(unrestored.learner!.store == BeliefStore() && !unrestored.profile.denies(.typeOver), name)
        precondition(unrestored.state.session.register("\"") == nil && unrestored.state.session.lastChange == nil, name)
    }

    // Undo only when going round: a ⌫ that took more, with no way to put off, presses no ⌘Z and counts a gap in uvim's model.
    var bare = textOffSim(keyProfile) { $0.deletesBeforeSelection = true }
    bare.type("x")
    precondition(bare.text == "say hlo world\nnext line" && bare.audits.map(\.verdict) == [.textOff] && bare.undos.isEmpty)
    precondition(bare.stays == [.blameless])
    precondition(bare.presses == 2 && bare.bells == 1 && bare.retries == 0 && bare.learner!.tally.misfit == 1)
    precondition(bare.state.field.mode == .normal && bare.selection == 5..<5)
    precondition(bare.state.session.register("\"") == nil && bare.state.session.lastChange == nil, "sol, round 1: the plan's bookkeeping goes")
    // LIN-3920, Slack's `D` where `insertText` is off: ⌫ on a written selection is put off, and ⌫ on one made by ⇧→ takes as much,
    // so the two agree and nothing is kept.
    var written = textOffSim(typing) { $0.deletesBeforeSelection = true }
    written.type("D")
    precondition(written.text == "say h\nnext line" && written.audits.map(\.verdict) == [.textOff, .textOff])
    precondition(written.stays == [.blameless] && written.undos == [.restored] && written.retries == 1 && written.bells == 0)
    precondition(written.learner!.lessons.last!.settled.map(\.reach) == [.withdrawn] && written.learner!.store == BeliefStore())
    precondition(written.learner!.tally.misfit == 1 && !written.profile.denies(.deleteOver))
    var bareChange = textOffSim(keyProfile) { $0.deletesBeforeSelection = true }
    typed("ciwbye<Esc>", into: &bareChange)
    precondition(bareChange.stays == [.blameless])
    precondition(bareChange.text == "saybye world\nnext line" && bareChange.bells == 1 && bareChange.undos.isEmpty,
                 "the Insert mode it entered stays, from where the caret read")

    // Two ways that leave the same text are the field's own behaviour: kept silently, the first way's verdict withdrawn.
    var agreed = textOffSim(axProfile) { $0.insertsBesideSelection = true; $0.typesBesideWrittenSelection = true }
    agreed.type("rx")
    precondition(agreed.audits.map(\.verdict) == [.textOff, .textOff] && agreed.undos == [.restored] && agreed.bells == 0)
    precondition(agreed.stays == [.refused], "the second way failed as the first did")
    precondition(agreed.learner!.lessons.last!.settled.map(\.reach) == [.withdrawn] && agreed.learner!.tally.misfit == 1)
    precondition(agreed.learner!.store == BeliefStore() && agreed.text == "say hexllo world\nnext line")

    // sol, rounds 1 and 2: an undo that took more is put right past the command's deadline, which stops only the retry after it.
    var overUndone = textOffSim(typing) { $0.typesBesideWrittenSelection = true; $0.undoesEditsTogether = true }
    overUndone.type("x")
    overUndone.retryDeadlinePassesInUndo = true
    overUndone.type("rb")
    precondition(overUndone.stays == [.blameless], "the retry's run stopped at the deadline, which blames no way")
    precondition(overUndone.text == "say helo world\nnext line" && overUndone.undos == [.redone], "the earlier x is not left undone")
    precondition(overUndone.audits.last?.verdict == .noEffect && overUndone.bells == 1, "the retry past the deadline types nothing")

    // sol, round 1: a second `textOff` that left other text is no agreement: a third way may still be put off, and nothing withdrawn.
    let first = Audit(.textOff, want: 6..<6, got: 6..<6)
    var table = Verdicts().putting(.insertText, offAfter: first, result: "say hexllo")!
    precondition(table.putting(.typeOver, offAfter: first, result: "say hexlo!") != nil && table.putting(.typeOver, offAfter: first, result: "say hexllo") == nil)
    precondition(table.close(after: .textOff, result: "say hexlo!").reach == .session)
    table = Verdicts().putting(.insertText, offAfter: first, result: "say hexllo")!
    precondition(table.close(after: .textOff, result: "say hexllo").reach == .withdrawn)

    // The budget is asked before the undo: none spent, the text is taken as it is, and nothing kept (sol, round 2).
    var spent = textOffSim(typing) { $0.typesBesideWrittenSelection = true }
    spent.retryBudget = 0
    spent.type("rx")
    precondition(spent.undos.isEmpty && spent.presses == 0 && spent.bells == 1 && !spent.profile.denies(.typeOver))
    precondition(spent.stays == [.budget])
    precondition(spent.learner!.store == BeliefStore())

    // sol, round 3: the budget asked again after the hold, and the deadline before ⌘Z, send no ⌘Z.
    var spentInHold = textOffSim(typing) { $0.typesBesideWrittenSelection = true }
    spentInHold.retryBudget = 1
    spentInHold.type("rx")
    precondition(spentInHold.stays == [.budget])
    precondition(spentInHold.undos.isEmpty && spentInHold.presses == 0 && spentInHold.bells == 1)
    var pastDeadline = textOffSim(typing) { $0.typesBesideWrittenSelection = true }
    pastDeadline.retryDeadlinePassed = true
    pastDeadline.type("rx")
    precondition(pastDeadline.stays == [.undoInterrupted], "the ⌘Z step was stopped, unlike an undo the field ignored")
    // sol, LIN-3845 round 2: a ⌘Z whose step aborts on the focus check after it was posted is interrupted, not unsent.
    var leftInUndo = textOffSim(typing) { $0.typesBesideWrittenSelection = true; $0.focusLeaves = (after: 1, unseen: 1, by: .click) }
    leftInUndo.type("rx")
    precondition(leftInUndo.audits.map(\.verdict) == [.textOff] && leftInUndo.stays == [.undoInterrupted] && leftInUndo.presses == 1)
    precondition(pastDeadline.undos == [.unrestored] && pastDeadline.presses == 0 && pastDeadline.text == "say hexllo world\nnext line")

    // sol, round 3: a guard that refuted the same way after three `textOff`s in one field keeps nothing either, so a field seeded
    // with that store fails as the third command did.
    var repeated = textOffSim(axProfile) { $0.insertsBesideSelection = true; $0.retryBudget = 0 }
    for _ in 1...Strikes.limit {
        repeated.refocus(.sameElement, text: "say hello world\nnext line", caret: 6)
        repeated.type("rx")
        precondition(repeated.text == "say hexllo world\nnext line" && repeated.learner!.lessons.last!.skip == .uncompared)
    }
    var seeded = textOffSim(axProfile, store: repeated.learner!.store) { $0.insertsBesideSelection = true; $0.retryBudget = 0 }
    seeded.type("rx")
    precondition(repeated.stays == Array(repeating: .budget, count: Strikes.limit) && seeded.stays == [.budget])
    precondition(repeated.learner!.store == BeliefStore() && seeded.text == repeated.text && seeded.bells == 1)

    // sol, round 2: the runtime's wait for the undo keeps the last text it read past an unanswered read, and reads one again.
    func scripted(_ reads: [String?], limit: Int = 25) -> (String?, Int) {
        var (index, ticks) = (0, 0)
        let shown = ValueWait.value("abc", from: "abXc", limit: Double(limit), read: {
            defer { index += 1 }
            return index < reads.count ? reads[index] : nil
        }, sleep: { ticks += 1 }, elapsed: { Double(ticks) })
        return (shown, index)
    }
    precondition(scripted(["abXc", nil, "abc"]) == ("abc", 3), "an unanswered read is read again")
    precondition(scripted(["ab", nil, nil], limit: 2) == ("ab", 3), "past its bound the last answered text stands")
    precondition(scripted(["ab", "ab"]) == ("ab", 2), "other text read twice is where the field settled")
    precondition(scripted(["abXc", "abXc", "abc"]) == ("abc", 3), "the attempt's text read twice is no answer yet")
    precondition(scripted([nil, nil], limit: 1) == (nil, 2))

    // sol, round 1: a Visual selection typed over is undone, and the selection the undo did not give back is written again.
    var visual = textOffSim(typing) { $0.typesBesideWrittenSelection = true }
    visual.type("viwU")
    precondition(visual.text == "say HELLO world\nnext line" && visual.undos == [.restored] && visual.retries == 1 && visual.bells == 0)
    precondition(visual.stays.isEmpty)
    precondition(visual.state.field.mode == .normal && visual.profile.denies(.typeOver))
    // sol, round 2: an unconfirmed web field's Visual selection past a break is not written again: restored, a beep, nothing kept.
    var pastBreak = Sim(text: "one\nsay hello world", caret: 10, profile: typing)
    (pastBreak.emulatesKeys, pastBreak.typesBesideWrittenSelection, pastBreak.webContent) = (true, true, true)
    pastBreak.learn(with: Sim.Learner(versions: Versions(app: "1"), probed: typing))
    pastBreak.type("viwU")
    precondition(pastBreak.text == "one\nsay hello world" && pastBreak.undos == [.restored] && pastBreak.retries == 0)
    precondition(pastBreak.stays == [.unplaced])
    precondition(pastBreak.bells == 1 && pastBreak.learner!.store == BeliefStore())

    // The fault matrix: from an empty store a command ends as Vim's does, retrying at most once and ringing nothing; or, where the
    // undo did not restore the text, rings; or two ways left the same text, which is withdrawn. From the store it filled it ends
    // where the empty one did, without retrying wherever that one met: a verdict kept only saves time.
    let commands = ["x", "dw", "dd", "D", "ciwbye<Esc>", "cwbye<Esc>", "s!<Esc>", "rx", "~", "J", "gUiw", "hlx", "viwd", "vllc!<Esc>",
                    "viwU", "v~", "Pa", "ix<Esc>", "o<Esc>"]
    let fields: [(String, CapabilityProfile, (inout Sim) -> Void)] = [
        ("typesBesideWrittenSelection", typing, { $0.typesBesideWrittenSelection = true }),
        ("insertsBesideSelection", axProfile, { $0.insertsBesideSelection = true }),
        ("both", axProfile, { $0.insertsBesideSelection = true; $0.typesBesideWrittenSelection = true }),
        ("deletesBesideWrittenSelection", typing, { $0.deletesBesideWrittenSelection = true }),
        ("typesAndDeletes", typing, { $0.typesBesideWrittenSelection = true; $0.deletesBesideWrittenSelection = true }),
    ]
    let undos: [(String, (inout Sim) -> Void)] = [
        ("restores", { _ in }), ("together", { $0.undoesEditsTogether = true }), ("ignored", { $0.ignoredChords = [.undo] }),
        ("late", { $0.undoesAfterWait = true }), ("spent", { $0.retryBudget = 0 }), ("spentInHold", { $0.retryBudget = 1 }),
        ("spentAfterUndo", { $0.retryBudget = 2 }), ("web", { $0.webContent = true }),
    ]
    for (field, profile, fault) in fields {
        for (undo, undoing) in undos {
            for keys in commands {
                var vim = textOffSim(profile)
                typed(keys, into: &vim)
                var empty = textOffSim(profile) { fault(&$0); undoing(&$0) }
                typed(keys, into: &empty)
                var full = textOffSim(profile, store: empty.learner!.store) { fault(&$0); undoing(&$0) }
                typed(keys, into: &full)
                let label = "\(field) \(undo) \(keys): vim \(ending(vim)) empty \(ending(empty)) \(empty.bells) full \(ending(full))"
                let met = ending(empty) == ending(vim) && empty.bells == vim.bells && empty.retries <= 1
                let rang = empty.bells > vim.bells
                let withdrawn = empty.learner!.lessons.last!.settled.map(\.reach) == [.withdrawn] && empty.undos == [.restored]
                precondition(met || rang || withdrawn && field == "both", label)
                precondition(ending(full) == ending(empty) && full.bells == empty.bells && (!met || full.retries == 0), label)
                if undo == "restores" || undo == "together" {
                    precondition(!empty.undos.contains(.unrestored) && (met || withdrawn), label)
                } else if undo == "spent" || undo == "spentInHold" {
                    precondition(empty.undos.isEmpty, label)
                } else if undo == "spentAfterUndo" || undo == "web" {
                    precondition(!empty.undos.contains(.unrestored), label)
                } else {
                    precondition(empty.undos.allSatisfy { $0 == .unrestored } && (empty.undos.isEmpty || rang), label)
                }
            }
        }
    }
}
