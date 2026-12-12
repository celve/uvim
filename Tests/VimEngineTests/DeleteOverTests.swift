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
}
