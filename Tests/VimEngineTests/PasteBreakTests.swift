/// Slack's composer drops a pasted lone line break, so `o`'s paste changed nothing and nothing was blamed (LIN-3922).
func slackSim(
    _ text: String, caret: Int, profile: CapabilityProfile = typingProfile, origin: String? = "app.slack.com",
    store: BeliefStore = BeliefStore(), app: String = "1", config: [Capability: ConfigChoice] = [:]
) -> Sim {
    var field = Sim(text: text, caret: caret, profile: profile)
    field.webContent = true
    field.fieldClasses = ["ql-editor"]
    field.dropsPastedBreak = true
    field.writesHoldNextArrow = true
    field.showsArrowsLate = true
    var learner = Sim.Learner(store: store, versions: Versions(app: app), probed: profile)
    learner.origin = origin
    for (capability, choice) in config { learner.config[capability] = choice }
    field.learn(with: learner)
    return field
}

private func outcome(_ field: Sim) -> String {
    "\(field.text.debugDescription) \(field.audits.map(\.verdict)) \(field.stays) retries=\(field.retries)"
}

func testPasteBreak() {
    precondition(EditorFacts.isSlackComposer(editor: "quill", origin: "app.slack.com"))
    precondition(!EditorFacts.isSlackComposer(editor: "quill", origin: "example.com"))
    precondition(!EditorFacts.isSlackComposer(editor: "prosemirror", origin: "app.slack.com"))
    precondition(EditorFacts(classes: ["ql-editor"]).isEmpty, "classes alone never name Slack's composer")
    precondition(CapabilityResolver.resolve(probed: typingProfile, config: [:], learned: []).profile.statuses[.pasteBreak] == .unknown)

    let literal = PhysicalPlan(steps: [.setSelection(3..<3), .settle(Expectation(selection: 3..<3)), .clipboardInsert("\n")])
    var routed = literal
    routed.pastesBreak = true
    let unchanged = Audit(.noEffect, want: nil, got: 3..<3)
    precondition(Verdicts.blame(unchanged, plan: routed, refuted: nil, abortedAt: nil) == .pasteBreak)
    precondition(Verdicts.blame(Audit(.textOff, want: 4..<4, got: 3..<3), plan: routed, refuted: nil, abortedAt: nil) == nil)
    precondition(Verdicts.blame(unchanged, plan: literal, refuted: nil, abortedAt: nil) == nil, "a paste no route replaces")
    precondition(routed.ways.contains(.pasteBreak) && !literal.ways.contains(.pasteBreak))

    var denied = typingProfile
    denied.statuses[.pasteBreak] = .unavailable
    let snapshot = { (profile: CapabilityProfile, editor: EditorFacts) in
        FieldSnapshot(capabilities: profile, text: "abc\ndef", selection: 1..<1, webContent: true, editor: editor)
    }
    for keys in ["o", "O"] {
        let trial = PhysicalPlanner.plan(plan(keys), snapshot: snapshot(typingProfile, .slackComposer))
        precondition(trial.steps.contains(.clipboardInsert("\n")) && trial.pastesBreak, "unknown, the plain paste is tried")
        precondition(!PhysicalPlanner.plan(plan(keys), snapshot: snapshot(typingProfile, [])).pastesBreak)
        precondition(PhysicalPlanner.plan(plan(keys), snapshot: snapshot(denied, [])).steps.contains(.clipboardInsert("\n")),
                     "outside Slack's composer a lone break pastes as it is")
        let steps = PhysicalPlanner.plan(plan(keys), snapshot: snapshot(denied, .slackComposer)).steps
        precondition(steps.contains(.clipboardInsert("\n\u{200B}")) && !steps.contains(.clipboardInsert("\n")),
                     "\(keys): \(steps.map(\.traceCode).joined())")
        let retry = PhysicalPlanner.planning(plan(keys), snapshot: snapshot(typingProfile, .slackComposer), putOff: [.insertText])
        precondition(retry.plan.steps.contains(.clipboardInsert("\n\u{200B}")), "the retry of a text write this command put off")
    }

    var field = slackSim("abc\ndef", caret: 1)
    field.type("o")
    precondition(field.text == "abc\n\ndef" && field.caret == 4 && field.state.field.mode == .insert && field.bells == 0
                 && field.audits.map(\.verdict) == [.noEffect, .met] && field.retries == 1 && field.stays.isEmpty, outcome(field))
    precondition(field.learner!.lessons.last?.kept == [.pasteBreak] && field.profile.denies(.pasteBreak))
    let store = field.learner!.store
    field.feed("<Esc>")
    field.type("jO")
    precondition(field.text == "abc\n\n\ndef" && field.caret == 5 && field.state.field.mode == .insert, outcome(field))
    precondition(field.retries == 1 && field.audits.last?.verdict == .met, "the learned way at once")

    var updated = slackSim("abc\ndef", caret: 1, store: store, app: "2")
    precondition(!updated.profile.denies(.pasteBreak), "a new Slack version tries the plain paste again")
    updated.type("o")
    precondition(updated.text == "abc\n\ndef" && updated.audits.map(\.verdict) == [.noEffect, .met] && updated.bells == 0,
                 outcome(updated))

    // A fresh field: the AX text write the probe claims changes nothing, and its retry, put back past late and dropped arrows,
    // pastes with the U+200B; the next `o` tries the plain paste and learns it.
    var fresh = slackSim("abc\ndef", caret: 1, profile: adding([.insertText], to: typingProfile))
    fresh.swallowsReplace = true
    fresh.type("o")
    precondition(fresh.text == "abc\n\ndef" && fresh.caret == 4 && fresh.state.field.mode == .insert && fresh.bells == 0
                 && fresh.audits.map(\.verdict) == [.noEffect, .met] && fresh.retries == 1 && fresh.stays.isEmpty, outcome(fresh))
    precondition(fresh.learner!.lessons.last!.kept == [.insertText] && !fresh.profile.denies(.pasteBreak))
    fresh.feed("<Esc>")
    fresh.type("o")
    precondition(fresh.text == "abc\n\n\ndef" && fresh.audits.suffix(2).map(\.verdict) == [.noEffect, .met] && fresh.retries == 2,
                 outcome(fresh))
    precondition(fresh.learner!.lessons.last!.kept == [.pasteBreak])

    var quill = slackSim("abc\ndef", caret: 1, origin: "example.com", config: [.pasteBreak: ConfigChoice(override: .off)])
    quill.dropsPastedBreak = false
    precondition(quill.profile.denies(.pasteBreak))
    quill.type("o")
    precondition(quill.text == "abc\n\ndef" && quill.audits.map(\.verdict) == [.met], "another Quill field gets no U+200B")

    // sol, round 4: a lone break no route pastes another way is not blamed, so its retry cannot compare the same paste.
    var blank = slackSim("abc\n\ndef", caret: 4, profile: removing([.drawCursor], from: typingProfile))
    blank.type("yyjP")
    precondition(blank.retries == 0 && blank.stays == [.blameless] && blank.learner!.tally.misfit == 0
                 && !blank.profile.denies(.pasteBreak), outcome(blank))
    var other = slackSim("abc\ndef", caret: 1, origin: "example.com")
    other.type("o")
    precondition(other.audits.map(\.verdict) == [.noEffect] && other.retries == 0 && other.stays == [.blameless]
                 && other.learner!.tally.misfit == 0 && !other.profile.denies(.pasteBreak), outcome(other))
}
