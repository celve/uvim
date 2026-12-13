// MARK: - ⌫ over a written selection (LIN-3920)

/// Slack's composer where `insertText` is broken: `x`, `ciw` and `D` write their selection and press ⌫, which at times deletes as
/// much one character before it.
private func deletingSim(store: BeliefStore = BeliefStore(), fault: (inout Sim) -> Void = { $0.deletesBesideWrittenSelection = true }) -> Sim {
    var sim = Sim(text: "say hello world\nnext line", caret: 6, profile: typingProfile)
    sim.emulatesKeys = true
    fault(&sim)
    sim.learn(with: Sim.Learner(store: store, versions: Versions(app: "1"), probed: typingProfile))
    return sim
}

private func typing(_ keys: String, into sim: inout Sim) {
    for (index, part) in keys.components(separatedBy: "<Esc>").enumerated() {
        if index > 0 { sim.feed("<Esc>") }
        sim.type(part)
    }
}

private func ending(_ sim: Sim) -> String {
    "\(sim.text.debugDescription) \(sim.caret) \(sim.state.field.mode)"
}

/// Slack's web composer, whose write lane reaches a paragraph's end by a range write and ⇧← back from the next paragraph.
private func chromiumSim(caret: Int, store: BeliefStore = BeliefStore(), fault: (inout Sim) -> Void) -> Sim {
    var sim = Sim(text: "say hello\nnext line\nthird", caret: caret, profile: typingProfile)
    (sim.emulatesKeys, sim.emptyParagraphs, sim.webContent) = (true, true, true)
    fault(&sim)
    sim.learn(with: Sim.Learner(store: store, versions: Versions(app: "1"), chromium: true, probed: typingProfile))
    return sim
}

/// A range written before the plan's first ⌫, which leaves out the block cursor drawn after it.
private func rangeWrites(_ plan: PhysicalPlan) -> Bool {
    plan.steps.prefix { $0 != .press(.deleteBack, count: 1) }
        .contains { if case .setSelection(let range) = $0 { return !range.isEmpty } else { return false } }
}

func testDeleteOver() {
    let resolved = CapabilityResolver.resolve(probed: typingProfile, config: [:], learned: [])
    precondition(resolved.profile.statuses[.deleteOver] == .unknown && !resolved.profile.denies(.deleteOver))
    let learned = CapabilityResolver.resolve(probed: typingProfile, config: [:], learned: [.deleteOver])
    precondition(learned.report.entries[.deleteOver] == CapabilityReport.Entry(status: .unavailable, source: .learned))
    let userOn = CapabilityResolver.resolve(probed: typingProfile, config: [.deleteOver: ConfigChoice(override: .on)], learned: [.deleteOver])
    precondition(userOn.profile.has(.deleteOver))

    let textOff = Audit(.textOff, want: 6..<6, got: 5..<5)
    let deleted = PhysicalPlan(steps: [.setSelection(6..<7), .settle(Expectation(selection: 6..<7)), .press(.deleteBack, count: 1)])
    precondition(Verdicts.blame(textOff, plan: deleted, refuted: nil, abortedAt: nil) == .deleteOver)
    precondition(deleted.ways == [.writeSelection, .deleteOver])
    precondition(Verdicts.blame(Audit(.noEffect, want: 6..<6, got: 6..<7), plan: deleted, refuted: nil, abortedAt: nil) == nil)
    let keyed = PhysicalPlan(steps: [.setSelection(6..<6), .press(.selectRight, count: 1), .press(.deleteBack, count: 1)])
    precondition(Verdicts.blame(textOff, plan: keyed, refuted: nil, abortedAt: nil) == nil && keyed.ways == [.writeSelection],
                 "⇧→ finished the selection")
    let atCaret = PhysicalPlan(steps: [.setSelection(6..<6), .press(.deleteBack, count: 1)])
    precondition(Verdicts.blame(textOff, plan: atCaret, refuted: nil, abortedAt: nil) == nil)
    let visual = PhysicalPlan(steps: [.press(.deleteBack, count: 1)])
    precondition(Verdicts.blame(textOff, plan: visual, refuted: nil, abortedAt: nil, written: true) == .deleteOver)

    for (keys, after) in [("x", "say helo world\nnext line"), ("ciwbye<Esc>", "say bye world\nnext line"), ("D", "say he\nnext line")] {
        var vim = deletingSim { _ in }
        typing(keys, into: &vim)
        var field = deletingSim()
        typing(keys, into: &field)
        let label = "\(keys): \(ending(field)) \(field.audits.map(\.verdict)) \(field.stays)"
        precondition(vim.text == after && ending(field) == ending(vim), label)
        // Undone, then the same command with the selection made by ⇧→ meets its goal, which keeps the verdict at once.
        precondition(field.audits.map(\.verdict) == [.textOff, .met] && field.undos == [.restored] && field.retries == 1, label)
        precondition(field.bells == 0 && field.stays.isEmpty, label)
        precondition(field.learner!.lessons.map(\.kept).filter { !$0.isEmpty } == [[.deleteOver]] && field.profile.denies(.deleteOver), label)
        precondition(field.profile.has(.writeSelection), "\(keys): the selection write is not blamed")
        precondition(broken(field.learner!.store, rung: field.learner!.rung, versions: field.learner!.versions) == [.deleteOver], label)

        // A planned `c` waits for its typed payload, so `diw` stands for `ciw`'s ⌫.
        let planned = physical(keys == "x" || keys == "D" ? keys : "diw", text: "say hello world\nnext line", caret: 6, profile: field.profile)
        precondition(planned.steps.contains { if case .press(.selectRight, _) = $0 { return true } else { return false } }, label)
        var seeded = deletingSim(store: field.learner!.store)
        typing(keys, into: &seeded)
        precondition(ending(seeded) == ending(vim) && seeded.retries == 0 && seeded.undos.isEmpty && seeded.bells == 0,
                     "\(keys): a field seeded with the verdict selects by keys at once")
    }

    var again = deletingSim()
    again.type("x")
    again.type("x")
    precondition(again.text == "say heo world\nnext line" && again.retries == 1 && again.undos == [.restored] && again.bells == 0)

    let trimmed = PhysicalPlan(steps: [.setSelection(5..<10), .press(.selectLeft, count: 1), .settle(Expectation(selection: 5..<9)),
                                       .press(.deleteBack, count: 1)])
    precondition(Verdicts.blame(textOff, plan: trimmed, refuted: nil, abortedAt: nil) == .deleteOver, "⇧← only trims the write's end")
    let checkedAfter = PhysicalPlan(steps: deleted.steps + [.press(.deleteBack, count: 1), .settle(Expectation(selection: 5..<5))])
    precondition(Verdicts.blame(textOff, plan: checkedAfter, refuted: nil, abortedAt: 4) == .deleteOver)
    precondition(Verdicts.blame(textOff, plan: checkedAfter, refuted: nil, abortedAt: 1) == nil, "a check before the ⌫")

    // sol, round 1: at a paragraph's end in Chromium, as Slack's D e497.c241 was.
    for (keys, caret) in [("D", 5), ("ciwbye<Esc>", 5), ("x", 8)] {
        var vim = chromiumSim(caret: caret) { _ in }
        typing(keys, into: &vim)
        var field = chromiumSim(caret: caret) { $0.deletesBesideWrittenSelection = true }
        typing(keys, into: &field)
        let label = "chromium \(keys): vim \(ending(vim)) field \(ending(field)) \(field.audits.map(\.verdict)) \(field.stays)"
        precondition(ending(field) == ending(vim) && field.audits.map(\.verdict) == [.textOff, .met], label)
        precondition(field.undos == [.restored] && field.retries == 1 && field.bells == 0 && field.profile.denies(.deleteOver), label)
        precondition(field.profile.has(.writeSelection), label)
        // sol, round 1: once denied, the operand is selected by keys alone, so Slack's held first ⇧← after a write costs nothing.
        var seeded = chromiumSim(caret: caret, store: field.learner!.store) { $0.deletesBesideWrittenSelection = true; $0.writesHoldNextArrow = true }
        typing(keys, into: &seeded)
        let seen = "\(label) seeded \(ending(seeded)) \(seeded.audits.map(\.verdict))"
        precondition(ending(seeded) == ending(vim) && seeded.retries == 0 && seeded.bells == 0 && seeded.profile.has(.writeSelection), seen)
    }
    var denied = typingProfile
    denied.statuses[.deleteOver] = .unavailable
    for keys in ["x", "D", "diw", "dd"] {
        let plan = physical(keys, text: "say hello world\nnext line", caret: 6, profile: denied)
        precondition(!rangeWrites(plan), "\(keys): \(plan.steps.map(\.traceCode).joined())")
        precondition(rangeWrites(physical(keys, text: "say hello world\nnext line", caret: 6, profile: typingProfile)), keys)
    }

    // sol, round 1: dd on the last line, whose check after the ⌫ above stops the run.
    var vimLast = deletingSim { _ in }
    vimLast.refocus(.sameElement, text: "say hello world\nnext line", caret: 16)
    vimLast.type("dd")
    var last = deletingSim()
    last.refocus(.sameElement, text: "say hello world\nnext line", caret: 16)
    last.type("dd")
    precondition(ending(last) == ending(vimLast) && last.undos == [.restored] && last.retries == 1 && last.bells == 0,
                 "dd last: vim \(ending(vimLast)) got \(ending(last)) \(last.audits.map(\.verdict)) \(last.stays)")
}
