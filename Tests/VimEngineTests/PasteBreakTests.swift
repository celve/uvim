/// Slack's composer drops the line break ending a paste, so `o`'s pasted `\n` changed nothing and nothing was blamed (LIN-3922).
func slackSim(_ text: String, caret: Int, drops: Bool = true) -> Sim {
    var field = Sim(text: text, caret: caret, profile: typingProfile)
    field.webContent = true
    field.dropsPastedBreak = drops
    field.writesHoldNextArrow = true
    field.learn(with: Sim.Learner(probed: typingProfile))
    return field
}

func testPasteBreak() {
    let resolved = CapabilityResolver.resolve(probed: typingProfile, config: [:], learned: [])
    precondition(resolved.profile.statuses[.pasteBreak] == .unknown)
    precondition(CapabilityResolver.resolve(probed: typingProfile, config: [:], learned: [.pasteBreak]).profile.denies(.pasteBreak))

    let pasted = PhysicalPlan(steps: [.setSelection(3..<3), .settle(Expectation(selection: 3..<3)), .clipboardInsert("\n")])
    precondition(Verdicts.blame(Audit(.noEffect, want: nil, got: 3..<3), plan: pasted, refuted: nil, abortedAt: nil) == .pasteBreak)
    precondition(Verdicts.blame(Audit(.textOff, want: 4..<4, got: 3..<3), plan: pasted, refuted: nil, abortedAt: nil) == .pasteBreak)
    precondition(Verdicts.blame(Audit(.selectionOff, want: 4..<4, got: 2..<2), plan: pasted, refuted: nil, abortedAt: nil) == nil,
                 "the text came out right")
    let inline = PhysicalPlan(steps: [.setSelection(3..<3), .clipboardInsert("a\nb")])
    precondition(Verdicts.blame(Audit(.noEffect, want: nil, got: 3..<3), plan: inline, refuted: nil, abortedAt: nil) == nil)
    precondition(pasted.ways.contains(.pasteBreak) && !inline.ways.contains(.pasteBreak))

    var denied = typingProfile
    denied.statuses[.pasteBreak] = .unavailable
    let snapshot = { (profile: CapabilityProfile) in
        FieldSnapshot(capabilities: profile, text: "abc\ndef", selection: 1..<1, webContent: true)
    }
    let unknownO = PhysicalPlanner.plan(plan("o"), snapshot: snapshot(typingProfile)).steps
    precondition(unknownO.contains(.clipboardInsert("\n")) && !unknownO.contains(.press(.newline, count: 1)))
    for keys in ["o", "O"] {
        let steps = PhysicalPlanner.plan(plan(keys), snapshot: snapshot(denied)).steps
        precondition(steps.contains(.press(.newline, count: 1)) && !steps.contains { if case .clipboardInsert = $0 { true } else { false } },
                     "\(keys): \(steps.map(\.traceCode).joined())")
    }
    precondition(PhysicalPlanner.paste("x\n", profile: denied) == [.clipboardInsert("x"), .press(.newline, count: 1)])
    precondition(PhysicalPlanner.paste("x\ny", profile: denied) == [.clipboardInsert("x\ny")])

    var field = slackSim("abc\ndef", caret: 1)
    field.type("o")
    precondition(field.text == "abc\n\ndef" && field.caret == 4 && field.state.field.mode == .insert
                 && field.audits.map(\.verdict) == [.noEffect, .met] && field.retries == 1 && field.bells == 0 && field.stays.isEmpty,
                 "\(field.text.debugDescription) \(field.audits.map(\.verdict)) \(field.stays)")
    precondition(field.learner!.lessons.last?.kept == [.pasteBreak] && field.profile.denies(.pasteBreak))
    precondition(broken(field.learner!.store, rung: field.learner!.rung, versions: field.learner!.versions) == [.pasteBreak])

    field.feed("<Esc>")
    field.type("jO")
    precondition(field.text == "abc\n\n\ndef" && field.caret == 5 && field.state.field.mode == .insert, "\(field.text.debugDescription)")
    precondition(field.retries == 1 && field.audits.last?.verdict == .met, "⇧⏎ at once, with nothing to retry")

    var pastes = slackSim("abc\ndef", caret: 1, drops: false)
    pastes.type("o")
    precondition(pastes.text == "abc\n\ndef" && pastes.retries == 0 && pastes.audits.map(\.verdict) == [.met])
    precondition(pastes.profile.statuses[.pasteBreak] == .unknown, "a paste that keeps its break teaches nothing")
}
