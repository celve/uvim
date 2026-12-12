/// Slack's composer drops a pasted lone line break, so `o`'s paste changed nothing and nothing was blamed (LIN-3922).
func slackSim(_ text: String, caret: Int, profile: CapabilityProfile = typingProfile, origin: String? = "app.slack.com") -> Sim {
    var field = Sim(text: text, caret: caret, profile: profile)
    field.webContent = true
    field.fieldClasses = ["ql-editor"]
    field.dropsPastedBreak = true
    field.writesHoldNextArrow = true
    field.showsArrowsLate = true
    var learner = Sim.Learner(probed: profile)
    learner.origin = origin
    field.learn(with: learner)
    return field
}

func testPasteBreak() {
    precondition(EditorFacts.dropsPastedBreak(editor: "quill", origin: "app.slack.com"))
    precondition(!EditorFacts.dropsPastedBreak(editor: "quill", origin: "example.com"))
    precondition(!EditorFacts.dropsPastedBreak(editor: "prosemirror", origin: "app.slack.com"))
    precondition(CapabilityResolver.resolve(probed: typingProfile, config: [:], learned: []).profile.statuses[.pasteBreak] == .unknown)
    let slack = CapabilityResolver.resolve(probed: typingProfile, dropsPastedBreak: true, config: [:], learned: [])
    precondition(slack.report.entries[.pasteBreak] == CapabilityReport.Entry(status: .unavailable, source: .probed))
    let userOn = CapabilityResolver.resolve(
        probed: typingProfile, dropsPastedBreak: true, config: [.pasteBreak: ConfigChoice(override: .on)], learned: []
    )
    precondition(userOn.profile.has(.pasteBreak))

    var denied = typingProfile
    denied.statuses[.pasteBreak] = .unavailable
    let snapshot = { (profile: CapabilityProfile, editor: EditorFacts) in
        FieldSnapshot(capabilities: profile, text: "abc\ndef", selection: 1..<1, webContent: true, editor: editor)
    }
    for keys in ["o", "O"] {
        precondition(PhysicalPlanner.plan(plan(keys), snapshot: snapshot(typingProfile, .quill)).steps.contains(.clipboardInsert("\n")))
        precondition(PhysicalPlanner.plan(plan(keys), snapshot: snapshot(denied, [])).steps.contains(.clipboardInsert("\n")),
                     "outside Quill a lone break pastes as it is")
        let steps = PhysicalPlanner.plan(plan(keys), snapshot: snapshot(denied, .quill)).steps
        precondition(steps.contains(.clipboardInsert("\n\u{200B}")) && !steps.contains(.clipboardInsert("\n")),
                     "\(keys): \(steps.map(\.traceCode).joined())")
    }

    var field = slackSim("abc\ndef", caret: 1)
    precondition(field.profile.denies(.pasteBreak))
    field.type("o")
    precondition(field.text == "abc\n\ndef" && field.caret == 4 && field.state.field.mode == .insert
                 && field.audits.map(\.verdict) == [.met] && field.retries == 0 && field.bells == 0,
                 "\(field.text.debugDescription) \(field.audits.map(\.verdict)) \(field.stays)")
    field.feed("<Esc>")
    field.type("jO")
    precondition(field.text == "abc\n\n\ndef" && field.caret == 5 && field.state.field.mode == .insert, "\(field.text.debugDescription)")

    // A fresh field: the AX text write the probe claims changes nothing, and the retry, put back past late arrows, pastes.
    var fresh = slackSim("abc\ndef", caret: 1, profile: adding([.insertText], to: typingProfile))
    fresh.swallowsReplace = true
    fresh.type("o")
    precondition(fresh.text == "abc\n\ndef" && fresh.caret == 4 && fresh.state.field.mode == .insert
                 && fresh.audits.map(\.verdict) == [.noEffect, .met] && fresh.retries == 1 && fresh.bells == 0 && fresh.stays.isEmpty,
                 "\(fresh.text.debugDescription) \(fresh.audits.map(\.verdict)) \(fresh.stays)")
    precondition(fresh.learner!.lessons.last?.kept == [.insertText])

    var elsewhere = Sim(text: "abc\ndef", caret: 1, profile: denied)
    elsewhere.webContent = true
    elsewhere.type("o")
    precondition(elsewhere.text == "abc\n\ndef" && elsewhere.audits.map(\.verdict) == [.met], "a field that keeps U+200B gets none")
}
