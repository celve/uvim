/// Where insertText is broken, as in Slack's composer: typing that keeps the selection is undone, learned, then avoided (LIN-3277).
let typingProfile = removing([.insertText], from: axProfile)

func typingSim(_ text: String, caret: Int) -> Sim {
    var field = Sim(text: text, caret: caret, profile: typingProfile)
    field.typesBesideWrittenSelection = true
    field.learn(with: Sim.Learner(probed: typingProfile))
    return field
}

func testTypeOver() {
    var denied = removing([.insertText], from: writeKeys)
    denied.statuses[.typeOver] = .unavailable
    let resolved = CapabilityResolver.resolve(probed: typingProfile, config: [:], learned: [])
    precondition(resolved.profile.statuses[.typeOver] == .unknown && !resolved.profile.denies(.typeOver))
    let learned = CapabilityResolver.resolve(probed: typingProfile, config: [:], learned: [.typeOver])
    precondition(learned.report.entries[.typeOver] == CapabilityReport.Entry(status: .unavailable, source: .learned))
    let userOn = CapabilityResolver.resolve(probed: typingProfile, config: [.typeOver: ConfigChoice(override: .on)], learned: [.typeOver])
    precondition(userOn.profile.has(.typeOver))

    let long = String(repeating: "ab", count: 10_000)
    precondition(PhysicalPlanner.removeInsertion(
        from: FieldSnapshot(capabilities: typingProfile, text: long + "a\u{301}a\u{301}c", selection: 0..<0),
        leaving: FieldSnapshot(capabilities: typingProfile, text: long + "a\u{301}c", selection: 0..<0)
    ) != nil, "the run is found past a long common text")
    precondition(PhysicalPlanner.removeInsertion(
        from: FieldSnapshot(capabilities: typingProfile, text: "abc", selection: 0..<0),
        leaving: FieldSnapshot(capabilities: typingProfile, text: "abd", selection: 0..<0)
    ) == nil, "a change that is no one inserted run is not removed")

    let typedOn = { (first: PhysicalStep) in PhysicalPlan(steps: [first, .settle(Expectation(length: 3)), .typeText("x")]) }
    precondition(typedOn(.setSelection(0..<1)).typesOverWrite() && typedOn(.setSelection(0..<1)).ways == [.writeSelection, .typeOver])
    precondition(!PhysicalPlan(steps: [.setSelection(0..<0), .press(.selectRight, count: 1), .typeText("x")]).typesOverWrite(),
                 "arrows finished the selection")
    precondition(!typedOn(.setSelection(1..<1)).typesOverWrite(), "typing at a written caret replaces nothing")

    var field = typingSim("hello world abc", caret: 12)
    precondition(field.profile.statuses[.typeOver] == .unknown)
    field.type("rx")
    // LIN-3694: the typing beside the selection is undone, and the same `r` made again by ⇧→ keeps the verdict at once.
    precondition(field.text == "hello world xbc" && field.audits.map(\.verdict) == [.textOff, .met] && field.undos == [.restored])
    precondition(field.retries == 1 && field.bells == 0 && field.state.field.mode == .normal)
    precondition(field.learner!.lessons.last?.kept == [.typeOver] && field.profile.denies(.typeOver))
    precondition(broken(field.learner!.store, rung: field.learner!.rung, versions: field.learner!.versions) == [.typeOver])

    let keyed = physical("rx", text: field.text, caret: field.caret, profile: field.profile)
    precondition(keyed.steps.contains(.press(.selectRight, count: 1)))
    field.type("hry")
    precondition(field.text == "hello world ybc" && field.retries == 1 && field.undos == [.restored])

    var together = typingSim("hello world abc", caret: 12)
    together.undoesEditsTogether = true
    together.type("xrb")
    precondition(together.text == "hello world bc" && together.undos == [.redone] && together.retries == 1 && together.bells == 0
                 && together.profile.denies(.typeOver),
                 "⇧⌘Z returns the earlier edit an undo step took back with the typing, which goes alone")

    var accent = typingSim("xa\u{301}bc", caret: 0)
    accent.undoesEditsTogether = true
    accent.type("xra")
    precondition(accent.text == "abc" && accent.undos == [.redone] && accent.profile.denies(.typeOver),
                 "the typed run ends on a whole character")

    let held = FieldSnapshot(
        capabilities: denied, text: "ab\nw\nzz", selection: 3..<3,
        breaks: ParagraphBreaks(offsets: [2, 4], hidden: [.init(at: 3, text: "")])
    )
    let folded = PhysicalPlanner.plan(LogicalPlanner.plan(RawCommand("rx"), state: .initial), snapshot: held).steps
    if let operand = folded.firstIndex(where: { if case .settle = $0 { return true }; return false }),
       let arrow = folded[operand...].firstIndex(of: .press(.selectRight, count: 1)) {
        precondition(folded[operand..<arrow].contains { if case .setSelection = $0 { return true }; return false },
                     "a folded line's start writes its caret from the held letter: \(folded.map(\.traceCode).joined())")
    } else {
        preconditionFailure("\(folded.map(\.traceCode).joined())")
    }

    for (keys, caret, after) in [("~", 0, "Hello world"), ("gUiw", 6, "hello WORLD"), ("J", 0, "hello world")] {
        let text = keys == "J" ? "hello\nworld" : "hello world"
        var over = typingSim(text, caret: caret)
        over.type(keys)
        precondition(over.text == after && over.undos == [.restored] && over.retries == 1 && over.bells == 0
                     && over.profile.denies(.typeOver), "\(keys): undone, then made by ⇧→ in the same command")
    }

    let doc = listCodeDoc.map(\.0).joined(separator: "\n")
    for (index, line) in listCodeDoc.enumerated() where line.0.first?.isLetter == true {
        var item = listCodeSim(denied, caret: lineStart(of: line.0, in: doc), spans: [])
        item.type("rx")
        let expected = listCodeDoc.enumerated().map { $0.offset == index ? "x" + $0.element.0.dropFirst() : $0.element.0 }
        precondition(item.text == expected.joined(separator: "\n") && item.settleFailures == 0,
                     "\(line.0): its first letter is selected by ⇧→ from a written caret \(item.text.debugDescription)")
    }

    for caret in [0, 34, 51, 66, 67, 82] {
        var host = codeSim(denied, caret: caret)
        let reference = codeSim(removing([.insertText], from: writeKeys), caret: caret)
        var replaced = reference
        replaced.type("rx")
        host.type("rx")
        precondition(host.text == replaced.text && host.bells == replaced.bells && host.settleFailures == 0,
                     "\(caret): ⇧→ over a code span's letter \(host.text.debugDescription) \(host.settleFailures)")
    }

    var plain = Sim(text: "hello world abc", caret: 12, profile: typingProfile)
    plain.learn(with: Sim.Learner(probed: typingProfile))
    plain.type("rx")
    precondition(plain.text == "hello world xbc" && plain.settleFailures == 0 && plain.profile.statuses[.typeOver] == .unknown)
    precondition(plain.audits.map(\.verdict) == [.met] && plain.undos.isEmpty && plain.learner!.lessons.last?.kept == [])
    precondition(!physical("rx", text: plain.text, caret: 12, profile: plain.profile).steps.contains(.press(.selectRight, count: 1)))

    var empty = Sim(text: "ab\n\ncd", caret: 3, profile: typingProfile)
    empty.type("rx")
    precondition(empty.text == "ab\n\ncd" && empty.bells == 1, "r on an empty line rings")
}
