// MARK: - The audit after a command (LIN-3607)

private func field(_ text: String?, _ selection: Range<Int>?, cursor: Range<Int>? = nil) -> FieldSnapshot {
    FieldSnapshot(capabilities: noCursorProfile, text: text, selection: selection, cursor: cursor)
}

private func verdict(_ goal: Goal?, after: FieldSnapshot?, before: FieldSnapshot = field("hello world", 6..<6)) -> Audit.Verdict {
    Audit.classify(before: before, goal: goal, after: after).verdict
}

private func goal(_ keys: String, text: String?, caret: Int?, profile: CapabilityProfile) -> Goal? {
    PhysicalPlanner.planning(
        LogicalPlanner.plan(RawCommand(keys), state: .initial),
        snapshot: FieldSnapshot(capabilities: profile, text: text, selection: caret.map { $0..<$0 })
    ).goal
}

let deleteBackTyping = removing([.insertText], from: noCursorProfile)

func testAudit() {
    precondition(goal("x", text: "hello world", caret: 6, profile: noCursorProfile)
        == Goal(text: "hello orld", selection: 6..<6, acted: 6..<7))
    precondition(goal("x", text: "hello world", caret: 6, profile: axProfile)?.selection == 6..<7, "the redrawn block cursor")
    precondition(goal("dd", text: "a\nb\nc", caret: 2, profile: noCursorProfile)?.text == "a\nc")
    precondition(goal("u", text: "hello", caret: 0, profile: axProfile)?.text == nil)
    precondition(goal("x", text: nil, caret: nil, profile: blindProfile) == Goal(text: nil, selection: nil))
    precondition(goal("x", text: "", caret: 0, profile: noCursorProfile) == Goal(text: "", selection: 0..<0),
                 "a plan that does nothing predicts the field as it is")

    let x = Goal(text: "hello orld", selection: 6..<6, acted: 6..<7)
    precondition(verdict(x, after: field("hello orld", 6..<6)) == .met)
    precondition(verdict(x, after: field("hello orld", 6..<7)) == .caretOff)
    precondition(verdict(x, after: field("hello world", 6..<6)) == .noEffect)
    precondition(verdict(x, after: field("hello world", 6..<7)) == .noEffect, "still on what it was about to delete")
    precondition(verdict(x, after: field("hello world", 2..<2)) == .selectionOff)
    precondition(verdict(x, after: field("hello rld", 6..<6)) == .textOff)
    precondition(verdict(x, after: nil) == .unreadable)
    precondition(verdict(x, after: field(nil, 6..<6)) == .unreadable)
    precondition(verdict(x, after: field("hello orld", nil)) == .unreadable, "a predicted caret no read answered")
    precondition(verdict(x, after: field("hello world", nil)) == .unreadable)
    precondition(verdict(nil, after: field("hello orld", 6..<6)) == .unreadable)
    precondition(verdict(Goal(text: nil, selection: nil), after: field("hello", 0..<0)) == .unreadable)
    precondition(verdict(Goal(text: "hello orld", selection: nil), after: field("hello orld", 3..<5)) == .met)
    precondition(verdict(Goal(text: "hello orld", selection: nil), after: field("hello orld", nil)) == .met)

    let block = field("hello world", 4..<5, cursor: 4..<5)
    let fromBlock = Goal(text: "hell world", selection: 4..<5, acted: 4..<5)
    precondition(verdict(fromBlock, after: field("hello world", 4..<4), before: block) == .noEffect, "the block cursor's gap")
    precondition(verdict(fromBlock, after: field("hell world", 4..<5), before: block) == .met)

    let motion = Goal(text: "hello world", selection: 8..<8)
    precondition(verdict(motion, after: field("hello world", 8..<8)) == .met)
    precondition(verdict(motion, after: field("hello world", 6..<6)) == .noEffect)
    precondition(verdict(motion, after: field("hello world", 7..<7)) == .caretOff)
    precondition(verdict(motion, after: field("hello word", 8..<8)) == .textOff)

    precondition(Audit.shape(from: "hello orld", to: "hello rld") == Audit.Shape(at: 6, removed: 1, inserted: 0))
    precondition(Audit.shape(from: "abc", to: "abcd") == Audit.Shape(at: 3, removed: 0, inserted: 1))
    precondition(Audit.shape(from: "abc", to: "xbc") == Audit.Shape(at: 0, removed: 1, inserted: 1))
    precondition(Audit.shape(from: "aaa", to: "aa") == Audit.Shape(at: 2, removed: 1, inserted: 0), "the run's last unit")
    precondition(Audit.shape(from: "", to: "\n") == Audit.Shape(at: 0, removed: 0, inserted: 1))

    precondition(Audit.classify(before: field("hello world", 6..<6), goal: x, after: field("hello orld", 6..<7)).traceFields
        == "caret-off want 6..6 got 6..7")
    precondition(Audit.classify(before: field("hello world", 6..<6), goal: x, after: field("hello rld", 6..<6)).traceFields
        == "text-off want 6..6 got 6..6 shape=@6-1+0")
    precondition(Audit.classify(before: field("hello world", 6..<6), goal: nil, after: nil).traceFields
        == "unreadable want nil got nil why=goal")
    precondition(Audit.classify(before: field("hello world", 6..<6), goal: x, after: nil).traceFields
        == "unreadable want 6..6 got nil why=read")

    // End to end, through the loop the runtime shares.
    var met = Sim(text: "hello world", caret: 6, profile: noCursorProfile)
    met.type("x")
    precondition(met.text == "hello orld" && met.audits.map(\.verdict) == [.met])
    var drawn = Sim(text: "hello world", caret: 6, profile: axProfile)
    drawn.type("xl")
    precondition(drawn.audits.map(\.verdict) == [.met], "the block cursor is the goal's, and a motion that ran is not audited")

    var selects = Sim(text: "hello world", caret: 6, profile: deleteBackTyping)
    selects.selectsAfterDelete = true
    selects.type("x")
    precondition(selects.text == "hello orld")
    precondition(selects.audits.last == Audit(.caretOff, want: 6..<6, got: 6..<7), "Slack 4.53.287 deleting by ⌫")

    var ignored = Sim(text: "hello world", caret: 6, profile: noCursorProfile)
    ignored.swallowsReplace = true
    ignored.type("x")
    precondition(ignored.text == "hello world" && ignored.settleFailures == 1)
    precondition(ignored.audits.map(\.verdict) == [.noEffect], "Slack's ignored insertText")

    var elsewhere = Sim(text: "hello world", caret: 6, profile: deleteBackTyping)
    elsewhere.reboundChords = [.deleteBack: .right]
    elsewhere.type("x")
    precondition(elsewhere.text == "hello world")
    precondition(elsewhere.audits.last == Audit(.selectionOff, want: 6..<6, got: 7..<7))

    var beside = typingSim("hello world abc", caret: 12)
    beside.type("rx")
    precondition(beside.text == "hello world abc", "the cleanup still takes the typing back")
    precondition(beside.audits.last?.verdict == .textOff && beside.audits.last?.shape == Audit.Shape(at: 13, removed: 0, inserted: 1),
                 "LIN-3277's typing beside the selection, read before the cleanup")

    var blind = Sim(text: "hello world", caret: 6, profile: blindProfile)
    blind.type("x")
    precondition(blind.audits.last == Audit(.unreadable, unread: .goal))

    // Observing only: the audit's read spends no fault a later read was meant to meet.
    var spent = Sim(text: "hello world", caret: 6, profile: noCursorProfile)
    spent.unansweredSelectionsAside = 1
    spent.type("x")
    precondition(spent.unansweredSelectionsAside == 1)
}
