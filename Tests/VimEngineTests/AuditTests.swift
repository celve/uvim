// MARK: - The audit after a command (LIN-3607)

private func field(_ text: String?, _ selection: Range<Int>?, cursor: Range<Int>? = nil) -> FieldSnapshot {
    FieldSnapshot(capabilities: noCursorProfile, text: text, selection: selection, cursor: cursor)
}

func verdict(_ goal: Goal?, after: FieldSnapshot?, before: FieldSnapshot = field("hello world", 6..<6)) -> Audit.Verdict {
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
    // LIN-3845: the audit line names why a failed attempt stayed, beside what the loop did.
    precondition(Audit.roundFields(retry: nil, undo: nil, stay: "blameless") == " stay=blameless")
    precondition(Audit.roundFields(retry: .typeOver, undo: "restored", stay: nil) == " retry=typeOver undo=restored")
    precondition(Audit.roundFields(retry: nil, undo: nil, stay: nil).isEmpty)
    precondition(goal("x", text: "hello world", caret: 6, profile: noCursorProfile)
        == Goal(text: "hello orld", selection: 6..<6, acted: 6..<7))
    precondition(goal("x", text: "hello world", caret: 6, profile: axProfile) == Goal(text: "hello orld", selection: 6..<6, cursor: 6..<7, acted: 6..<7),
                 "the caret is the redrawn block cursor's gap")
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

    let behind = Goal(text: "hello orld", selection: 6..<6, cursor: 6..<7, acted: 6..<7)
    precondition(verdict(behind, after: field("hello orld", 6..<7)) == .met)
    precondition(verdict(behind, after: field("hello orld", 6..<6)) == .met, "Chrome shows the cursor's write some milliseconds late")
    precondition(verdict(behind, after: field("hello orld", 5..<6)) == .caretOff)

    let block = field("hello world", 4..<5, cursor: 4..<5)
    let fromBlock = Goal(text: "hell world", selection: 4..<4, cursor: 4..<5, acted: 4..<5)
    precondition(verdict(fromBlock, after: field("hello world", 4..<4), before: block) == .noEffect, "the block cursor's gap")
    precondition(verdict(fromBlock, after: field("hell world", 4..<5), before: block) == .met)

    let same = Goal(text: "hello world", selection: 6..<7, acted: 6..<7)
    precondition(verdict(same, after: field("hello world", 6..<7)) == .met, "`r` over the same letter")
    precondition(verdict(same, after: field("hello world", 6..<6)) == .noEffect)
    precondition(verdict(Goal(text: "hello world", selection: 7..<7, acted: 6..<7), after: field("hello world", 6..<7)) == .caretOff,
                 "a caret moved onto the operand is no unchanged caret")

    let motion = Goal(text: "hello world", selection: 8..<8)
    precondition(verdict(motion, after: field("hello world", 8..<8)) == .met)
    precondition(verdict(motion, after: field("hello world", 6..<6)) == .noEffect)
    precondition(verdict(motion, after: field("hello world", 7..<7)) == .caretOff)
    precondition(verdict(motion, after: field("hello word", 8..<8)) == .textOff)

    // Both reads through the field model: the walk failing after the edit leaves the markers' lines in the text.
    let dia1Full = dia1Build(caret: 68, memo: nil)
    let dia1Unfolded = dia1Build(caret: 68, memo: FieldDocument.Memo(
        request: dia1Full.memo!.request, blocks: dia1Tree.count,
        document: FieldDocument(markers: dia1Raw, emptyParagraphs: dia1Full.memo!.document.emptyParagraphs,
                                candidates: dia1Full.memo!.document.candidates, found: nil)
    )).snapshot
    precondition(!dia1Full.snapshot.incomplete && dia1Unfolded.incomplete && dia1Unfolded.text != dia1Full.snapshot.text)
    let unchanged = Goal(text: dia1Full.snapshot.text, selection: 66..<66)
    precondition(Audit.classify(before: dia1Full.snapshot, goal: unchanged, after: dia1Unfolded)
        == Audit(.unreadable, want: 66..<66, got: dia1Unfolded.selection, unread: .model))
    precondition(Audit.classify(before: dia1Unfolded, goal: Goal(text: dia1Unfolded.text, selection: nil), after: dia1Full.snapshot)
        .unread == .model, "nor a goal planned on the markers' lines")
    precondition(Audit.classify(before: dia1Unfolded, goal: Goal(text: dia1Unfolded.text, selection: nil), after: nil).unread == .model,
                 "which the loop reads nothing for")
    precondition(verdict(unchanged, after: dia1Build(caret: 67, memo: dia1Full.memo).snapshot, before: dia1Full.snapshot) == .met,
                 "a caret inside or after the marker `2.` is one place")
    precondition(verdict(unchanged, after: dia1Build(caret: 66, memo: dia1Full.memo).snapshot, before: dia1Full.snapshot) == .caretOff,
                 "the line above's end, before it, is another")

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

    var undone = Sim(text: "hello world", caret: 6, profile: noCursorProfile)
    undone.type("xu")
    undone.feed("<C-r>")
    precondition(undone.text == "hello orld")
    precondition(undone.audits == [Audit(.met, want: 6..<6, got: 6..<6), Audit(.unreadable, unread: .goal), Audit(.unreadable, unread: .goal)],
                 "undo and redo change text by ⌘Z, and predict none")

    var redrawn = Sim(text: "hello world", caret: 6, profile: removing([.insertText], from: axProfile))
    redrawn.selectsAfterDelete = true
    redrawn.type("x")
    precondition(redrawn.audits.last == Audit(.met, want: 6..<6, got: 6..<7), "the block cursor's redraw covers the selected character")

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
    precondition(beside.text == "hello world xbc", "LIN-3694: the typing is undone and the command goes round")
    precondition(beside.audits.first?.verdict == .textOff && beside.audits.first?.shape == Audit.Shape(at: 13, removed: 0, inserted: 1),
                 "LIN-3277's typing beside the selection, read before the undo")

    var blind = Sim(text: "hello world", caret: 6, profile: blindProfile)
    blind.type("x")
    precondition(blind.audits.last == Audit(.unreadable, unread: .goal))

    // Observing only: the audit's read spends no fault a later read was meant to meet.
    var spent = Sim(text: "hello world", caret: 6, profile: noCursorProfile)
    spent.unansweredSelectionsAside = 1
    spent.type("x")
    precondition(spent.unansweredSelectionsAside == 1)
}

// One Quill list item, `•` generated: the walk confirms its marker only from the marker text.
private func bullet(_ value: String, caret: Int, markerText: String?) -> FieldSnapshot {
    let end = value.utf16.count
    let tree = fakeTree("0/L/0/\(end) 0.0/G/0/\(end) 0.0.0/G/0/1 0.0.0.0/Tg/0/1 0.0.1/T/1/\(end)", linear: false)
    let sides: [ParagraphBreaks.End: ParagraphBreaks.Side?] = [.lower: .start(skipping: 0), .upper: .start(skipping: 0)]
    guard case .done(let aligned) = MarkerReads.aligning(value: value, range: caret..<caret, text: markerText, sides: sides) else {
        preconditionFailure()
    }
    var reads = FieldSnapshot.Reads(
        field: FieldReads(text: value, plain: caret..<caret, markers: aligned.reads), length: end, webContent: true, blocks: 1,
        marked: caret..<caret, markerText: aligned.text, sides: sides
    )
    var memo: FieldDocument.Memo?
    return FieldSnapshot.Step.run(taking: { need in
        switch need {
        case .side(let end): reads.sides.updateValue(.start(skipping: 0), forKey: end)
        case .emptyParagraph: reads.inEmptyParagraph = false
        case .document(let request, _): memo = documentWalk(request, tree, roots: nil)
        }
    }) {
        FieldSnapshot.build(reads, capabilities: keyProfile, answer: .textContent, anchor: nil, cursor: nil, memo: memo)
    }.snapshot
}

func testAuditOneLineMarkers() {
    let cat = bullet("\u{2022}cat", caret: 1, markerText: "\u{2022}cat")
    precondition(cat.text == "cat" && cat.selection == 0..<0 && !cat.incomplete, "\(String(describing: cat.text))")
    let x = Goal(text: "at", selection: 0..<0, acted: 0..<1)
    precondition(verdict(x, after: bullet("\u{2022}at", caret: 1, markerText: "\u{2022}at"), before: cat) == .met)
    let unread = bullet("\u{2022}at", caret: 1, markerText: nil)
    precondition(unread.text == "\u{2022}at" && unread.incomplete, "the marker stays as text")
    precondition(Audit.classify(before: cat, goal: x, after: unread).unread == .model, "sol, round 2: not text-off")
    let unaligned = bullet("\u{2022}at", caret: 1, markerText: "\u{2022}at\n\n")
    precondition(unaligned.incomplete && Audit.classify(before: cat, goal: x, after: unaligned).unread == .model)
    precondition(!bullet("cat", caret: 0, markerText: nil).incomplete, "a line with no marker's shape needs no marker text")

    let valueRead = FieldSnapshot(capabilities: keyProfile, text: "\u{2022}at", selection: 1..<1)
    precondition(Audit.classify(before: cat, goal: x, after: valueRead).unread == .model, "a read under another offsets answer")
}
